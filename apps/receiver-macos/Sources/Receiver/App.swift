import AppKit
#if MONITOROS_UPDATES
import Sparkle
#endif
import MetalKit
import InputLink
import AccessUI
import ServiceManagement

@main
final class ReceiverApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    #if MONITOROS_UPDATES
    private var updates: SPUStandardUpdaterController?
    #endif
    @MainActor private lazy var permissions = Permissions(.receiver)
    private var input: Input!
    private var window: NSWindow!
    private var video: MTKView!
    private var renderer: Renderer!
    private let message = NSTextField(labelWithString: String(localized: "Looking for Thunderbolt Bridge…"))
    private let stats = NSTextField(labelWithString: "")
    private var activity: NSObjectProtocol?

    @MainActor static func main() {
        let app = NSApplication.shared
        let delegate = ReceiverApp()
        app.setActivationPolicy(.regular)
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        let actions = NSMenu()
        let item = menu.addItem(withTitle: "ACV Receiver", action: nil, keyEquivalent: "")
        item.submenu = actions
        permissions.addMenuItem(to: actions)
        actions.addItem(withTitle: String(localized: "Display Information"), action: #selector(showInfo),
                        keyEquivalent: "i").target = self
        actions.addItem(withTitle: String(localized: "Toggle Full Screen"), action: #selector(NSWindow.toggleFullScreen(_:)),
                        keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]
        actions.addItem(withTitle: String(localized: "Live Performance"), action: #selector(toggleStats(_:)),
                        keyEquivalent: "p").target = self
        let speakers = actions.addItem(withTitle: String(localized: "Prefer Built-In Speakers"),
                                       action: #selector(toggleSpeakers(_:)), keyEquivalent: "")
        speakers.target = self
        speakers.state = UserDefaults.standard.bool(forKey: "preferBuiltInSpeakers") ? .on : .off
        let login = actions.addItem(withTitle: String(localized: "Open at Login"), action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        actions.addItem(withTitle: String(localized: "About ACV Receiver"),
                      action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                      keyEquivalent: "").target = NSApp
        #if MONITOROS_UPDATES
        updates = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        actions.addItem(withTitle: String(localized: "Check for Updates…"),
                      action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                      keyEquivalent: "").target = updates
        #endif
        actions.addItem(withTitle: String(localized: "Quit ACV Receiver"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = menu
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw Failure(String(localized: "Metal is required")) }
            renderer = try Renderer(device: device)
        } catch {
            let alert = NSAlert()
            alert.messageText = String(localized: "Cannot start ACV Receiver")
            alert.informativeText = String(describing: error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let rect = NSRect(x: 0, y: 0, width: 960, height: 540)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .resizable, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "ACV Receiver"
        window.delegate = self
        window.isReleasedWhenClosed = false
        window.collectionBehavior = .fullScreenPrimary
        window.backgroundColor = .black
        window.colorSpace = .displayP3
        window.minSize = NSSize(width: 520, height: 300)
        let content = NSView(frame: rect)
        window.contentView = content
        video = MTKView(frame: rect, device: renderer.device)
        video.delegate = renderer
        video.isPaused = true
        video.enableSetNeedsDisplay = true
        video.autoresizingMask = [.width, .height]
        video.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        video.isHidden = true
        content.addSubview(video)
        message.textColor = .white
        message.alignment = .center
        message.font = .systemFont(ofSize: 18, weight: .medium)
        message.maximumNumberOfLines = 0
        message.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(message)
        NSLayoutConstraint.activate([
            message.centerXAnchor.constraint(equalTo: content.centerXAnchor),
            message.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            message.widthAnchor.constraint(equalTo: content.widthAnchor, multiplier: 0.9)
        ])
        stats.isHidden = true
        stats.font = .monospacedSystemFont(ofSize: 12, weight: .medium)
        stats.textColor = .white
        stats.drawsBackground = true
        stats.backgroundColor = .black.withAlphaComponent(0.84)
        stats.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(stats)
        NSLayoutConstraint.activate([
            stats.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            stats.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
            stats.heightAnchor.constraint(equalToConstant: 26)
        ])
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.stats.stringValue = self.renderer.statistics.sample() }
        }
        input = Input(window: window, view: video, menu: actions, permissions: permissions)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        DispatchQueue.global(qos: .userInteractive).async { [renderer = renderer!] in
            Self.serve(renderer, notify: { status in
                DispatchQueue.main.async { self.update(status) }
            }, attach: { path in
                DispatchQueue.main.async { self.input.attach(path) }
            }, reply: { record in
                DispatchQueue.main.async { self.input.reply(record) }
            })
        }
    }

    @objc private func toggleSpeakers(_ item: NSMenuItem) {
        item.state = item.state == .on ? .off : .on
        UserDefaults.standard.set(item.state == .on, forKey: "preferBuiltInSpeakers")
    }

    @objc private func toggleStats(_ item: NSMenuItem) {
        stats.isHidden.toggle()
        item.state = stats.isHidden ? .off : .on
    }

    @objc private func toggleLogin(_ item: NSMenuItem) {
        do {
            let service = SMAppService.mainApp
            if item.state == .on { try service.unregister() } else { try service.register() }
            item.state = service.status == .enabled ? .on : .off
            if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func showInfo() {
        let size = video.drawableSize
        let native = size == CGSize(width: 5120, height: 2880)
        let alert = NSAlert()
        alert.messageText = renderer.visible ? "5K · " + renderer.statistics.format : String(localized: "Waiting for video")
        alert.informativeText = "Metal · \(Int(size.width)) × \(Int(size.height)) px\n" +
            (native ? String(localized: "Native resolution · one video pixel per output pixel.") :
                String(localized: "For native output, enter full screen and use the default Retina display setting."))
        alert.beginSheetModal(for: window)
    }

    @MainActor private func update(_ status: String?) {
        let playing = status == nil
        if let status { message.stringValue = status }
        if playing != renderer.visible {
            permissions.connected = playing
            renderer.visible = playing
            video.isHidden = !playing
            message.isHidden = playing
            if playing {
                activity = ProcessInfo.processInfo.beginActivity(
                    options: [.idleDisplaySleepDisabled, .userInitiated], reason: "Receiving a Mac display")
                if !window.styleMask.contains(.fullScreen) { window.toggleFullScreen(nil) }
                NSCursor.setHiddenUntilMouseMoves(true)
                input.hint()
            } else if let activity {
                ProcessInfo.processInfo.endActivity(activity)
                self.activity = nil
                NSCursor.setHiddenUntilMouseMoves(false)
            }
        }
        if playing { video.needsDisplay = true }
    }

    nonisolated private static func serve(_ renderer: Renderer, notify: (String?) -> Void,
                                          attach: (ReturnPath?) -> Void, reply: @escaping (Data) -> Void) {
        while true {
            do {
                guard let bridge = Bridge.current() else {
                    throw Failure(String(localized: "Connect a Thunderbolt cable and enable Thunderbolt Bridge (bridge0)"))
                }
                try bridge.listenForVideo(status: { notify($0) }) { fd in
                    attach(ReturnPath(fd))
                    defer { attach(nil) }
                    var stream = VideoStream(fd: fd)
                    stream.onReply = reply
                    let speakers = Speakers()
                    defer { speakers.stop() }
                    stream.onAudio = { data in
                        renderer.statistics.sound(data.count)
                        speakers.play(data)
                    }
                    while true {
                        try autoreleasepool { try renderer.upload(&stream) }
                        notify(nil)
                    }
                }
            } catch { notify(String(describing: error)) }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { input?.stopSharing(); input?.pause() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
