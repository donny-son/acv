import AppKit
import InputLink

// Only events delivered to this app's key window are eligible for forwarding.
@MainActor
final class Input: NSObject {
    private let window: NSWindow
    private let view: NSView
    private let banner = NSTextField(labelWithString: "")
    private var path: ReturnPath?
    private var pairing: Pairing?
    private var channel: Channel?
    private var authorized = false
    private var active = false
    private var monitor: Any?
    private var timer: Timer?
    private var modifiers = Set<UInt8>()
    private var generation = 0

    init(window: NSWindow, view: NSView, menu: NSMenu) {
        self.window = window
        self.view = view
        super.init()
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
        menu.insertItem(withTitle: "Pair or Resume Input", action: #selector(toggle),
                        keyEquivalent: "k", at: 0).target = self
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
            name: NSWindow.didResignKeyNotification, object: window)
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
            name: NSApplication.didResignActiveNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(pause),
            name: NSWorkspace.willSleepNotification, object: nil)
    }

    func attach(_ socket: ReturnPath?) {
        pause()
        path = socket
        pairing = nil
        channel = nil
        authorized = false
        banner.isHidden = true
        generation += 1
    }

    func hint() {
        if path != nil && !active && pairing == nil { show("Press ⌘K here to pair the iMac keyboard and mouse") }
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
        guard let path, !view.isHidden else { show("Connect the 5K display first."); return }
        if active { pause(); return }
        if authorized { start(); return }
        guard pairing == nil else { return }
        let key = Pairing()
        pairing = key
        show("Waiting for the MacBook…", persistent: true)
        do { try path.sendRecord(key.hello) } catch { attach(nil); return }
        DispatchQueue.main.asyncAfter(deadline: .now()+65) { [weak self] in
            guard let self, self.pairing?.hello == key.hello else { return }
            self.pairing = nil
            self.show("Pairing timed out. Press ⌘K to retry.")
        }
    }

    func reply(_ record: Data) {
        guard let pairing else { return }
        do {
            if record.starts(with: "MOSKEY01".utf8) {
                let link = try pairing.connect(record, sender: false)
                channel = link
                show("Compare on MacBook   " + link.code + "   ·   Approve only if identical", persistent: true)
            } else if let channel {
                let result = try channel.open(record)
                self.pairing = nil
                authorized = result.kind == .ready
                if authorized {
                    show("Paired. Press ⌘K to control the MacBook. Control–Option–Esc releases input.", persistent: true)
                } else {
                    show("Control unavailable. Check Accessibility on the MacBook, then press ⌘K.", persistent: true)
                }
            }
        } catch {
            attach(nil)
            show("Pairing failed. Reconnect the display.")
        }
    }

    private func start() {
        guard window.isKeyWindow, !active, authorized, window.attachedSheet == nil else { return }
        active = true
        show("Controlling MacBook   ·   Control–Option–Esc to release")
        NSCursor.hide()
        let mask: NSEvent.EventTypeMask = [.keyDown,.keyUp,.flagsChanged,.mouseMoved,.scrollWheel,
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
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        timer?.invalidate()
        timer = nil
        modifiers.removeAll()
        NSCursor.unhide()
        send(Packet(.pause))
        show("Local input   ·   ⌘K to resume")
    }

    private func send(_ packet: Packet) {
        guard let channel, let path else { return }
        do { try path.sendRecord(channel.seal(packet)) }
        catch {
            self.path = nil
            pause()
            authorized = false
            show("Input disconnected")
        }
    }

    private func forward(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        let raw = UInt64(flags.rawValue)
        switch event.type {
        case .keyDown, .keyUp, .flagsChanged:
            if event.keyCode == 53 && flags.contains([.control,.option]) {
                pause()
                return true
            }
            guard event.keyCode < 128 else { return false }
            let code = UInt8(event.keyCode)
            if event.type == .flagsChanged {
                let mask: NSEvent.ModifierFlags
                switch code {
                case 54,55: mask = .command
                case 56,60: mask = .shift
                case 58,61: mask = .option
                case 59,62: mask = .control
                case 63: mask = .function
                default: return false
                }
                let down = flags.contains(mask) && !modifiers.contains(code)
                if down { modifiers.insert(code) } else if modifiers.remove(code) == nil { return true }
                send(Packet(.modifier, code: code, clicks: down ? 1 : 0, flags: raw))
            } else {
                send(Packet(event.type == .keyDown ? .keyDown : .keyUp,
                            code: code, clicks: event.isARepeat ? 1 : 0, flags: raw))
            }
            return true
        default: break
        }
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
