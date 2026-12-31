import AppKit
import InputLink
import AccessUI
import AVFoundation

// Capture shortcuts only during explicit control with the receiver in front.
@MainActor
final class Input: NSObject {
    private let permissions: Permissions
    private let window: NSWindow
    private let view: NSView
    private let banner = NSTextField(labelWithString: "")
    private var path: ReturnPath?
    private var pairing: Pairing?
    private let trust = Remembered(sender: false)
    private var channel: Channel?
    private var authorized = false
    private var active = false
    private var monitor: Any?
    private var keyboardTap: CFMachPort?
    private var keyboardSource: CFRunLoopSource?
    private var timer: Timer?
    private var capabilities: UInt8 = 0
    private var captures: [Kind: PeripheralCapture] = [:]
    private var controls: [Kind: NSMenuItem] = [:]
    private let indicator = NSTextField(labelWithString: "")
    private var wantsCapsLock = false
    private var capsLock: CapsLock?
    private var keys = Keyboard()
    private var generation = 0

    init(window: NSWindow, view: NSView, menu: NSMenu, permissions: Permissions) {
        self.permissions = permissions
        self.window = window
        self.view = view
        super.init()
        for (kind, title) in [(Kind.camera, String(localized: "Share iMac Camera")),
                              (.microphone, String(localized: "Share iMac Microphone"))] {
            let item = menu.addItem(withTitle: title, action: #selector(toggleCapture(_:)), keyEquivalent: "")
            item.target = self
            controls[kind] = item
        }
        indicator.isHidden = true
        indicator.drawsBackground = true
        indicator.backgroundColor = .black
        indicator.textColor = .white
        indicator.translatesAutoresizingMaskIntoConstraints = false
        view.superview?.addSubview(indicator)
        NSLayoutConstraint.activate([
            indicator.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            indicator.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -16)
        ])
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
                     NSWorkspace.screensDidSleepNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(stopSharing), name: name, object: nil)
        }
        NotificationCenter.default.addObserver(self, selector: #selector(stopSharing),
            name: NSApplication.didResignActiveNotification, object: nil)
        window.acceptsMouseMovedEvents = true
        banner.drawsBackground = true
        banner.backgroundColor = NSColor.black.withAlphaComponent(0.9)
        banner.textColor = .white
        banner.alignment = .center
        banner.font = .monospacedSystemFont(ofSize: 15, weight: .medium)
        banner.maximumNumberOfLines = 3
        banner.isHidden = true
        banner.translatesAutoresizingMaskIntoConstraints = false
        window.contentView?.addSubview(banner)
        NSLayoutConstraint.activate([
            banner.topAnchor.constraint(equalTo: view.topAnchor, constant: 36),
            banner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            banner.widthAnchor.constraint(equalTo: view.widthAnchor, multiplier: 0.85)
        ])
        menu.insertItem(withTitle: String(localized: "Pair or Resume Input"), action: #selector(toggle),
                        keyEquivalent: "k", at: 0).target = self
        menu.addItem(withTitle: String(localized: "Forget Paired Mac"), action: #selector(forget), keyEquivalent: "").target = self
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
            name: NSWindow.didResignKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
            name: NSApplication.didResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(pause),
            name: NSWorkspace.willSleepNotification, object: nil)
    }

    @objc private func toggleCapture(_ item: NSMenuItem) {
        guard let kind = controls.first(where: { $0.value === item })?.key else { return }
        if captures[kind] != nil { stopCapture(kind); return }
        guard authorized, let channel, let path else { show(String(localized: "Pair first with ⌘K.")); return }
        guard capabilities & (kind == .camera ? 2 : 4) != 0 else {
            show(String(localized: "Install the corresponding ACV device on the sending Mac and reconnect."))
            return
        }
        let media: AVMediaType = kind == .camera ? .video : .audio
        guard AVCaptureDevice.authorizationStatus(for: media) == .authorized else {
            // Do not start sharing just because permission was granted.
            permissions.show(kind == .camera ? .camera : .microphone)
            return
        }
        let capture = PeripheralCapture(kind: kind) { [weak self, weak path, weak channel] data in
            guard let self, let path, let channel, self.channel === channel,
                  self.path === path, self.authorized, self.captures[kind] != nil else { return }
            guard let data else {
                self.stopCapture(kind)
                self.show(String(localized: "Capture failed. Check device access in Privacy & Security."))
                return
            }
            do { try path.sendMedia(kind, data: data, channel: channel) }
            catch { self.attach(nil) }
        }
        captures[kind] = capture
        updateIndicator()
        capture.start()
    }

    private func updateIndicator() {
        for (kind, item) in controls { item.state = captures[kind] == nil ? .off : .on }
        indicator.stringValue = " 🔴 " + captures.keys.compactMap { controls[$0]?.title }.joined(separator: " · ") + " "
        indicator.isHidden = captures.isEmpty
    }

    private func stopCapture(_ kind: Kind) {
        guard let capture = captures.removeValue(forKey: kind) else { return }
        capture.stop()
        updateIndicator()
        if let channel, let path {
            do { try path.sendRecord(channel.sealMedia(kind, data: Data())) }
            catch { self.path = nil; authorized = false }
        }
    }

    @objc func stopSharing() {
        stopCapture(.camera)
        stopCapture(.microphone)
    }

    func attach(_ socket: ReturnPath?) {
        stopSharing()
        pause()
        path = socket
        pairing = nil
        channel = nil
        authorized = false
        banner.isHidden = true
        generation += 1
    }

    @objc private func forget() {
        stopSharing()
        pause()
        guard trust.forget() else { show(String(localized: "Could not delete the Keychain item.")); return }
        authorized = false
        pairing = nil
        channel = nil
        show(String(localized: "Pairing removed. Press ⌘K to pair again."))
    }

    func hint() {
        if let saved = trust.load(), path != nil { begin(saved); return }
        if path != nil && !active && pairing == nil { show(String(localized: "Press ⌘K here to pair the iMac keyboard and mouse")) }
    }

    private func show(_ text: String, persistent: Bool = false) {
        banner.stringValue = text
        banner.isHidden = false
        generation += 1
        let current = generation
        if !persistent {
            DispatchQueue.main.asyncAfter(deadline: .now()+4) { [weak self] in
                if self?.generation == current { self?.banner.isHidden = true }
            }
        }
    }

    @objc private func toggle() {
        guard path != nil, !view.isHidden else { show(String(localized: "Connect the 5K display first.")); return }
        if active { pause(); return }
        if authorized { start(); return }
        guard pairing == nil else { return }
        begin(trust.load() ?? Pairing())
    }

    private func begin(_ key: Pairing) {
        guard let path else { return }
        pairing = key
        show(String(localized: "Waiting for the MacBook…"), persistent: true)
        do { try path.sendRecord(key.hello) } catch { attach(nil); return }
        DispatchQueue.main.asyncAfter(deadline: .now()+65) { [weak self] in
            guard let self, self.pairing?.hello == key.hello else { return }
            self.pairing = nil
            self.show(String(localized: "Pairing timed out. Press ⌘K to retry."))
        }
    }

    func reply(_ record: Data) {
        guard let pairing else { return }
        do {
            if record.starts(with: "MOSKEY01".utf8) {
                let link = try pairing.connect(record, sender: false)
                guard !pairing.hasPin || pairing.recognizes(link) else {
                    self.pairing = nil
                    show(String(localized: "Mac identity changed. Verify the Mac before choosing Forget Paired Mac."), persistent: true)
                    return
                }
                channel = link
                show(String(format: String(localized: "Compare with the MacBook · %@ · Approve only if identical"), link.code), persistent: true)
            } else if let channel {
                let result = try channel.open(record)
                self.pairing = nil
                capabilities = result.clicks
                wantsCapsLock = result.clicks & 1 != 0
                authorized = result.kind == .ready
                if authorized {
                    if result.code == 1 && !pairing.recognizes(channel) &&
                        !trust.save(pairing, peer: channel.peer) {
                        show(String(localized: "Paired for this session. Keychain save failed. Press ⌘K to start."))
                    } else {
                        show(String(localized: "Paired · ⌘K to control the MacBook · Control–Option–Esc to release"))
                    }
                } else {
                    let message = result.code == 2
                        ? String(localized: "Pairing declined or timed out. Press ⌘K to retry.")
                        : String(localized: "Control unavailable. Check Accessibility on the MacBook, then press ⌘K.")
                    show(message, persistent: true)
                }
            }
        } catch {
            attach(nil)
            show(String(localized: "Pairing failed. Reconnect the display."))
        }
    }

    // Session head runs before the system shortcut dispatcher. An AppKit
    // local monitor alone never receives shortcuts like Command-Space.
    private func installKeyboard() -> Bool {
        guard AXIsProcessTrusted() else { return false }
        let mask = [CGEventType.keyDown, .keyUp, .flagsChanged].reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << $1.rawValue)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap,
            options: .defaultTap, eventsOfInterest: mask, callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                let input = Unmanaged<Input>.fromOpaque(context).takeUnretainedValue()
                let consumed = MainActor.assumeIsolated { input.keyboard(type, event) }
                return consumed ? nil : Unmanaged.passUnretained(event)
            }, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            CFMachPortInvalidate(tap)
            return false
        }
        keyboardTap = tap
        keyboardSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        return true
    }

    private func keyboard(_ type: CGEventType, _ event: CGEvent) -> Bool {
        guard active, NSApp.isActive, window.isKeyWindow, window.attachedSheet == nil,
              type != .tapDisabledByTimeout, type != .tapDisabledByUserInput else {
            pause()
            return false
        }
        if capsLock != nil && type == .flagsChanged && event.getIntegerValueField(.keyboardEventKeycode) == 57 {
            return true
        }
        switch keys.route(type, event) {
        case .local: return false
        case .release: pause()
        case .consume: break
        case .forward(let packet): send(packet)
        }
        return true
    }

    private func start() {
        guard window.isKeyWindow, !active, authorized, window.attachedSheet == nil else { return }
        guard installKeyboard() else {
            permissions.show(.control)
            show(String(localized: "Allow ACV Receiver in Accessibility on this iMac, then press ⌘K again."), persistent: true)
            return
        }
        active = true
        if wantsCapsLock && CGPreflightListenEventAccess() {
            capsLock = CapsLock { [weak self] down in
                guard let self, self.active, NSApp.isActive, self.window.isKeyWindow else { return }
                self.send(Packet(down ? .keyDown : .keyUp, code: 57))
            }
        }
        if wantsCapsLock && capsLock == nil {
            show(String(localized: "Caps Lock unavailable. Release control and check Input Monitoring in Permissions."))
        } else {
            show(String(localized: "Controlling MacBook · Control–Option–Esc to release"))
        }
        NSCursor.hide()
        let mask: NSEvent.EventTypeMask = [.mouseMoved,.scrollWheel,
            .leftMouseDown,.leftMouseUp,.leftMouseDragged,.rightMouseDown,.rightMouseUp,
            .rightMouseDragged,.otherMouseDown,.otherMouseUp,.otherMouseDragged]
        monitor = NSEvent.addLocalMonitorForEvents(matching: mask) { [weak self] event in
            guard let self, self.active, self.window.isKeyWindow,
                  event.window === self.window || event.window == nil else { return event }
            return self.forward(event) ? nil : event
        }
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.send(Packet(.heartbeat)) }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    @objc func pause() {
        guard active else { return }
        active = false
        capsLock = nil
        if let keyboardTap { CGEvent.tapEnable(tap: keyboardTap, enable: false) }
        if let keyboardSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), keyboardSource, .commonModes) }
        if let keyboardTap { CFMachPortInvalidate(keyboardTap) }
        keyboardSource = nil
        keyboardTap = nil
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        keys = Keyboard()
        NSCursor.unhide()
        send(Packet(.pause))
        show(String(localized: "Local input · ⌘K to resume"))
    }

    private func send(_ packet: Packet) {
        guard let channel, let path else { return }
        do { try path.sendRecord(channel.seal(packet)) }
        catch {
            self.path = nil
            stopSharing()
            pause()
            authorized = false
            show(String(localized: "Input disconnected"))
        }
    }

    private func forward(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        let raw = UInt64(flags.rawValue)
        let kind: Kind
        switch event.type {
        case .leftMouseDown,.rightMouseDown,.otherMouseDown: kind = .down
        case .leftMouseUp,.rightMouseUp,.otherMouseUp: kind = .up
        case .leftMouseDragged,.rightMouseDragged,.otherMouseDragged: kind = .drag
        case .scrollWheel: kind = .scroll
        default: kind = .move
        }
        let pos = view.convert(event.locationInWindow, from: nil)
        guard let point = Packet.position(pos, in: view.bounds.size) else {
            if kind == .up || kind == .drag { pause() }
            return false
        }
        let x = Float(point.x), y = Float(point.y)
        if kind == .scroll {
            let scale: CGFloat = event.hasPreciseScrollingDeltas ? 1 : 10
            send(Packet(kind, flags: raw, x: x, y: y,
                        dx: Float(event.scrollingDeltaX * scale), dy: Float(event.scrollingDeltaY * scale)))
        } else {
            let button = kind == .move ? 0 : event.buttonNumber
            guard (0...2).contains(button) else { return false }
            let clicks = kind == .down || kind == .up ? UInt8(clamping: event.clickCount) : 0
            send(Packet(kind, code: UInt8(button), clicks: clicks, flags: raw, x: x, y: y))
        }
        return true
    }
}
