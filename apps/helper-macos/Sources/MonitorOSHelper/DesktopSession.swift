#if MONITOROS_VIDEO_ONLY
import AppKit
import IOKit.ps
import InputLink
import MonitorOSCapture

// Bound to one video connection. Never retain pairing or power assertions
// across disconnect, system sleep, or helper termination.
@MainActor
final class DesktopSession: NSObject {
    // This executable lives in ACV.app/Contents/Helpers.
    private static let resources: Bundle = {
        let app = URL(fileURLWithPath: CommandLine.arguments[0])
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return Bundle(url: app) ?? .main
    }()
    private let display: CGDirectDisplayID
    private let transport: MonitorOSAsyncFrameTransport
    private var path: ReturnPath?
    private var channel: Channel?
    private var approved = false
    private var nextControlCheck: TimeInterval?
    private var pairing: Pairing?
    private let trust = Remembered(sender: true)
    private let remember = NSButton(checkboxWithTitle: String(localized: "Remember this iMac on both computers", bundle: DesktopSession.resources), target: nil, action: nil)
    private var panel: NSPanel?
    private lazy var peripherals = PeripheralOutput()
    private var hidPost: ((Packet) -> Bool)?
    private var hidReset: (() -> Void)?
    private var mapper: KeyMappings?
    private var keys = Set<UInt8>()
    private var buttons = Set<UInt8>()
    private var lastPoint = CGPoint.zero
    private var lastInput = ProcessInfo.processInfo.systemUptime
    private var activity: NSObjectProtocol?
    private var lastClosed: Bool?
    private(set) var reconnect = false

    init(display: CGDirectDisplayID, transport: MonitorOSAsyncFrameTransport, mappings: Bool, swap: Bool) {
        #if canImport(CoreHID)
        if #available(macOS 15, *), !mappings, !swap,
           UserDefaults(suiteName: "com.monitorOS.controller")?.bool(forKey: "experimentalVirtualKeyboard") == true {
            if let hid = VirtualKeyboard() {
                hidPost = hid.post
                hidReset = hid.reset
            } else { print("ACV: virtual keyboard unavailable, using CGEvent") }
        }
        #endif
        if mappings || swap {
            do {
                let url = FileManager.default.homeDirectoryForCurrentUser
                    .appendingPathComponent(".config/karabiner/karabiner.json")
                mapper = try KeyMappings(profile: mappings ? Data(contentsOf: url) : nil, swap: swap)
                print("ACV: loaded \(mapper?.count ?? 0) keyboard rules")
            } catch {
                print("ACV: cannot read Karabiner profile")
                mapper = try? KeyMappings(profile: nil, swap: swap)
            }
        }
        self.display = display
        self.transport = transport
        super.init()
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.didWakeNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            center.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        path = ReturnPath(transport.videoSocket)
        path?.listen { [weak self] record in self?.receive(record) }
        tick()
    }

    @objc private func suspend() {
        reconnect = true
        stop()
    }

    func stop() {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        path = nil
        if approved { peripherals.stop() }
        approved = false
        panel?.orderOut(nil)
        panel = nil
        releaseAll()
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    func tick() {
        guard !reconnect else { return }
        if let nextControlCheck, ProcessInfo.processInfo.systemUptime >= nextControlCheck {
            if CGPreflightPostEventAccess() {
                self.nextControlCheck = nil
                AccessReport.send(.controlReady)
            } else { self.nextControlCheck = ProcessInfo.processInfo.systemUptime + 2 }
        }
        if ProcessInfo.processInfo.systemUptime - lastInput > 2 { releaseAll() }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return }
        defer { IOObjectRelease(root) }
        func property(_ key: String) -> Bool? {
            IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? Bool
        }
        let closed = property("AppleClamshellState") == true
        if lastClosed != closed {
            print("monitorOS: lid closed=\(closed), lid causes sleep=\(String(describing: property("AppleClamshellCausesSleep")))")
            lastClosed = closed
        }
        // macOS decides whether closed-display mode is supported. In that
        // mode prevent idle sleep only while plugged in and actively connected.
        var powered = false
        if closed, let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            powered = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == "AC Power"
        }
        if powered && activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.idleDisplaySleepDisabled, .idleSystemSleepDisabled], reason: "5K closed-display session")
        } else if !powered, let activity {
            ProcessInfo.processInfo.endActivity(activity)
            self.activity = nil
        }
    }

    private func receive(_ data: Data?) {
        guard !reconnect else { return }
        guard let data else { suspend(); return }
        do {
            if data.starts(with: "MOSKEY01".utf8) {
                guard panel == nil else { return }
                releaseAll()
                if approved { peripherals.stop() }
                approved = false
                let pairing = trust.load() ?? Pairing()
                self.pairing = pairing
                let link = try pairing.connect(data, sender: true)
                channel = link
                transport.sendInputReply(pairing.hello)
                if pairing.recognizes(link), CGPreflightPostEventAccess() {
                    // Input still requires a valid authenticated record under this session's fresh key.
                    reply(true, saved: true)
                } else { showRequest(link.code) }
                return
            }
            guard approved, let channel else { return }
            if data.starts(with: "ACVMED01".utf8) {
                let (kind, payload) = try channel.openMedia(data)
                peripherals.receive(kind, payload)
                return
            }
            let packet = try channel.open(data)
            lastInput = ProcessInfo.processInfo.systemUptime
            guard CGDisplayIsActive(display) == 1, CGDisplayIsAsleep(display) == 0,
                  CGPreflightPostEventAccess() else { suspend(); return }
            switch packet.kind {
            case .pause: releaseAll()
            case .heartbeat: break
            case .ready: throw LinkError.invalid
            default:
                for event in mapper?.route(packet) ?? [packet] { post(event) }
            }
        } catch { suspend() }
    }

    private func showRequest(_ code: String) {
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 500, height: 240),
                            styleMask: [.titled], backing: .buffered, defer: false)
        panel.title = String(localized: "ACV · Allow iMac control?", bundle: DesktopSession.resources)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        let text = NSTextField(wrappingLabelWithString:
            String(localized: "Allow keyboard and mouse control only if you started pairing and the iMac shows this same code.", bundle: DesktopSession.resources))
        text.frame = NSRect(x: 24, y: 143, width: 452, height: 80)
        let label = NSTextField(labelWithString: code)
        label.font = .monospacedSystemFont(ofSize: 23, weight: .medium)
        label.frame = NSRect(x: 24, y: 103, width: 372, height: 34)
        let deny = NSButton(title: String(localized: "Deny", bundle: DesktopSession.resources), target: self, action: #selector(denyControl))
        let allow = NSButton(title: String(localized: "Allow Control", bundle: DesktopSession.resources), target: self, action: #selector(allowControl))
        deny.frame = NSRect(x: 181, y: 18, width: 120, height: 34)
        allow.frame = NSRect(x: 301, y: 18, width: 175, height: 34)
        remember.state = .off
        remember.frame = NSRect(x: 24, y: 64, width: 452, height: 28)
        for view in [text, label, deny, allow, remember] { panel.contentView?.addSubview(view) }
        self.panel = panel
        panel.center()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self, weak panel] in
            if let panel, self?.panel === panel { self?.denyControl() }
        }
    }

    @objc private func denyControl() { reply(false, declined: true) }
    @objc private func allowControl() {
        let allow = CGPreflightPostEventAccess()
        if !allow {
            nextControlCheck = ProcessInfo.processInfo.systemUptime + 2
            AccessReport.send(.needsControl)
        }
        var saved = false
        if allow, remember.state == .on, let pairing, let channel {
            saved = trust.save(pairing, peer: channel.peer)
        }
        reply(allow, saved: saved)
    }

    private func reply(_ allow: Bool, saved: Bool = false, declined: Bool = false) {
        panel?.orderOut(nil)
        panel = nil
        approved = allow
        // Legacy receivers ignore the capabilities byte on the ready packet.
        var capabilities: UInt8 = allow ? peripherals.capabilities : 0
        if mapper?.mapsCapsLock == true || hidPost != nil { capabilities |= 1 }
        let response = Packet(allow ? .ready : .pause, code: declined ? 2 : (saved ? 1 : 0), clicks: capabilities)
        if let data = try? channel?.seal(response) {
            transport.sendInputReply(data)
        }
    }

    private func post(_ p: Packet) {
        let bounds = CGDisplayBounds(display)
        let point = CGPoint(x: bounds.minX + CGFloat(p.x) * max(0, bounds.width-1),
                            y: bounds.minY + CGFloat(p.y) * max(0, bounds.height-1))
        let event: CGEvent?
        switch p.kind {
        case .keyDown, .keyUp, .modifier:
            if hidPost?(p) == true { return }
            let down = p.kind == .keyDown || (p.kind == .modifier && p.clicks != 0)
            if down { keys.insert(p.code) } else { keys.remove(p.code) }
            event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(p.code), keyDown: down)
            if p.kind == .modifier { event?.type = .flagsChanged }
            if p.kind == .keyDown && p.clicks != 0 {
                event?.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
            }
        case .scroll:
            event = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                            wheel1: Int32(p.dy.rounded()), wheel2: Int32(p.dx.rounded()), wheel3: 0)
            event?.location = point
        case .down, .up, .move, .drag:
            guard p.code <= 2, let button = CGMouseButton(rawValue: UInt32(p.code)) else { return }
            let types: [CGEventType]
            switch p.kind {
            case .down: buttons.insert(p.code); types = [.leftMouseDown,.rightMouseDown,.otherMouseDown]
            case .up: buttons.remove(p.code); types = [.leftMouseUp,.rightMouseUp,.otherMouseUp]
            case .drag: types = [.leftMouseDragged,.rightMouseDragged,.otherMouseDragged]
            default: types = [.mouseMoved,.mouseMoved,.mouseMoved]
            }
            lastPoint = point
            event = CGEvent(mouseEventSource: nil, mouseType: types[Int(p.code)],
                            mouseCursorPosition: point, mouseButton: button)
            event?.setIntegerValueField(.mouseEventClickState, value: Int64(p.clicks))
        default: return
        }
        event?.flags = p.postingFlags(heldKeys: keys)
        event?.post(tap: .cghidEventTap)
    }

    private func releaseAll() {
        hidReset?()
        mapper?.reset()
        for key in keys {
            let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false)
            event?.flags = []
            event?.post(tap: .cghidEventTap)
        }
        keys.removeAll()
        let types: [CGEventType] = [.leftMouseUp, .rightMouseUp, .otherMouseUp]
        for button in buttons {
            guard let b = CGMouseButton(rawValue: UInt32(button)) else { continue }
            CGEvent(mouseEventSource: nil, mouseType: types[Int(button)],
                    mouseCursorPosition: lastPoint, mouseButton: b)?.post(tap: .cghidEventTap)
        }
        buttons.removeAll()
    }
}
#endif
