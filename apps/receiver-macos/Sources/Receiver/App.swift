import AppKit
import MetalKit
import InputLink

@main
final class ReceiverApp: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var input: Input!
    private var window: NSWindow!
    private var video: MTKView!
    private var renderer: Renderer!
    private let message = NSTextField(labelWithString: "Looking for Thunderbolt Bridge…")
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
        let item = menu.addItem(withTitle: "Receiver", action: nil, keyEquivalent: "")
        item.submenu = actions
        actions.addItem(withTitle: "Display Information", action: #selector(showInfo),
                        keyEquivalent: "i").target = self
        actions.addItem(withTitle: "Toggle Full Screen", action: #selector(NSWindow.toggleFullScreen(_:)),
                        keyEquivalent: "f").keyEquivalentModifierMask = [.command, .control]
        actions.addItem(withTitle: "Quit Receiver", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        NSApp.mainMenu = menu
        do {
            guard let device = MTLCreateSystemDefaultDevice() else { throw Failure("Metal is required") }
            renderer = try Renderer(device: device)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Cannot start monitorOS Receiver"
            alert.informativeText = String(describing: error)
            alert.runModal()
            NSApp.terminate(nil)
            return
        }

        let rect = NSRect(x: 0, y: 0, width: 960, height: 540)
        window = NSWindow(contentRect: rect, styleMask: [.titled, .resizable, .closable, .miniaturizable],
                          backing: .buffered, defer: false)
        window.title = "monitorOS Receiver"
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
        input = Input(window: window, view: video, menu: actions)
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

    @objc private func showInfo() {
        let size = video.drawableSize
        let native = size == CGSize(width: 5120, height: 2880)
        let alert = NSAlert()
        alert.messageText = renderer.visible ? "5K video · 4:2:2" : "Waiting for video"
        alert.informativeText = "Metal output is \(Int(size.width)) × \(Int(size.height)) pixels. " +
            (native ? "The video maps one-to-one to the drawable." :
                "For native output, enter full screen and use the default Retina display setting.")
        alert.beginSheetModal(for: window)
    }

    @MainActor private func update(_ status: String?) {
        let playing = status == nil
        if let status { message.stringValue = status }
        if playing != renderer.visible {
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
                    throw Failure("Connect a Thunderbolt cable and enable Thunderbolt Bridge (bridge0)")
                }
                try bridge.listenForVideo(status: { notify($0) }) { fd in
                    attach(ReturnPath(fd))
                    defer { attach(nil) }
                    var stream = VideoStream(fd: fd)
                    stream.onReply = reply
                    while true {
                        try autoreleasepool { try renderer.upload(&stream) }
                        notify(nil)
                    }
                }
            } catch { notify(String(describing: error)) }
            Thread.sleep(forTimeInterval: 1)
        }
    }

    func applicationWillTerminate(_ notification: Notification) { input?.pause() }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}
