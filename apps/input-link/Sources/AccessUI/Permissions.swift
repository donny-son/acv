import AppKit
import AVFoundation
import SwiftUI

public enum MacRole {
    case sender, receiver

    func items(localNetwork: Bool) -> [Access] {
        var rows: [Access] = self == .sender ? [.screen] : []
        if localNetwork { rows.append(.network) }
        rows += self == .sender ? [.control] : [.control, .monitor, .camera, .microphone]
        return rows
    }
}

public enum Access: String, Identifiable {
    case screen = "ScreenCapture"
    case network = "LocalNetwork"
    case control = "Accessibility"
    case monitor = "ListenEvent"
    case camera = "Camera"
    case microphone = "Microphone"
    public var id: String { rawValue }
    var symbol: String {
        switch self {
        case .screen: return "display"
        case .network: return "network"
        case .control: return "accessibility"
        case .monitor: return "keyboard"
        case .camera: return "video"
        case .microphone: return "mic"
        }
    }
    var title: String {
        switch self {
        case .screen: return String(localized: "Screen Recording")
        case .network: return String(localized: "Local Network")
        case .control: return String(localized: "Accessibility")
        case .monitor: return String(localized: "Input Monitoring")
        case .camera: return String(localized: "Camera")
        case .microphone: return String(localized: "Microphone")
        }
    }

    func detail(_ role: MacRole) -> String {
        switch self {
        case .screen: return String(localized: "Required to send your desktop to the iMac.")
        case .network: return String(localized: "Find the other Mac on Thunderbolt Bridge.")
        case .control:
            return role == .sender ? String(localized: "Accept the iMac keyboard and mouse.") :
                String(localized: "Forward keys and shortcuts. Press ⌘K to retry.")
        case .monitor: return String(localized: "Only for Caps Lock tap and hold rules.")
        case .camera: return String(localized: "Only when you choose to share video.")
        case .microphone: return String(localized: "Only when you choose to share audio input.")
        }
    }

    // Fail closed for CLI tools and unrelated apps. Never omit the bundle ID.
    func resetArguments(role: MacRole, bundle: String?) -> [String]? {
        let expected = role == .sender ? "com.monitorOS.controller" : "com.monitorOS.receiver"
        guard bundle == expected, self != .network, role.items(localNetwork: false).contains(self) else { return nil }
        // Both appear under Accessibility in System Settings. The sender posts
        // CGEvents, while the receiver checks the general AX trust decision.
        let service = self == .control && role == .sender ? "PostEvent" : rawValue
        return ["reset", service, expected]
    }

    var settings: URL {
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + rawValue)!
    }
}

enum Check: Equatable {
    case ready, off, unknown, restricted, connected, notRequested, restart

    static func media(_ status: AVAuthorizationStatus) -> Check {
        switch status {
        case .authorized: return .ready
        case .notDetermined: return .notRequested
        case .restricted: return .restricted
        default: return .off
        }
    }

    var label: String {
        switch self {
        case .restart: return String(localized: "Quit & Reopen")
        case .ready: return String(localized: "Allowed")
        case .off: return String(localized: "Off")
        case .unknown: return String(localized: "Check manually")
        case .restricted: return String(localized: "Restricted")
        case .connected: return String(localized: "Connected")
        case .notRequested: return String(localized: "Not requested")
        }
    }
}

@MainActor public final class Permissions: NSObject, ObservableObject, NSWindowDelegate {
    public let role: MacRole
    let items: [Access]
    @Published private(set) var checks = [Access: Check]()
    @Published private(set) var focus: Access?
    private var window: NSPanel?
    private var timer: Timer?
    @Published private(set) var notice: String?
    @Published private(set) var resetting = false
    @Published private var requested = Set<Access>()
    public var networkDenied = false
    public var helperScreenBlocked = false
    public var connected = false {
        didSet {
            if connected { networkDenied = false }
            if window?.isVisible == true { refresh() }
        }
    }
    public var helperControl: Bool? { didSet { if window?.isVisible == true { refresh() } } }

    public init(_ role: MacRole) {
        self.role = role
        if #available(macOS 15, *) { items = role.items(localNetwork: true) }
        else { items = role.items(localNetwork: false) }
        super.init()
    }

    public func addMenuItem(to menu: NSMenu) {
        menu.addItem(withTitle: String(localized: "Permissions…"), action: #selector(openPanel),
                     keyEquivalent: ",").target = self
    }

    @objc private func openPanel() { show() }

    public func show(_ affected: Access? = nil) {
        notice = nil
        focus = affected
        refresh()
        if window == nil {
            let panel = NSPanel(contentRect: .zero, styleMask: [.titled, .closable],
                                backing: .buffered, defer: false)
            panel.title = String(localized: "Permissions")
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.isFloatingPanel = false
            panel.collectionBehavior = [.fullScreenAuxiliary, .moveToActiveSpace]
            panel.delegate = self
            let view = NSHostingView(rootView: PermissionView(model: self))
            panel.contentView = view
            panel.setContentSize(view.fittingSize)
            panel.center()
            window = panel
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
    }

    public func windowWillClose(_ notification: Notification) {
        timer?.invalidate()
        timer = nil
        window = nil
    }

    func refresh() {
        var next = [Access: Check]()
        for access in items {
            switch access {
            case .screen: next[access] = helperScreenBlocked ? .restart : (CGPreflightScreenCaptureAccess() ? .ready : .off)
            case .network: next[access] = connected ? .connected : (networkDenied ? .off : .unknown)
            case .control:
                let granted = role == .sender ? (helperControl != false && CGPreflightPostEventAccess()) : AXIsProcessTrusted()
                next[access] = granted ? .ready : .off
            case .monitor: next[access] = CGPreflightListenEventAccess() ? .ready : .off
            case .camera: next[access] = .media(AVCaptureDevice.authorizationStatus(for: .video))
            case .microphone: next[access] = .media(AVCaptureDevice.authorizationStatus(for: .audio))
            }
        }
        if checks != next { checks = next }
    }

    func canRequest(_ access: Access) -> Bool {
        if access == .camera || access == .microphone { return checks[access] == .notRequested }
        return access != .network && checks[access] == .off && !requested.contains(access)
    }

    var resettable: [Access] {
        items.filter { item in
            (checks[item] == .off || checks[item] == .restart) &&
            item.resetArguments(role: role, bundle: Bundle.main.bundleIdentifier) != nil
        }
    }

    func reset(_ item: Access) {
        refresh()
        guard !resetting, resettable.contains(item),
              let args = item.resetArguments(role: role, bundle: Bundle.main.bundleIdentifier) else { return }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        process.arguments = args
        process.standardOutput = FileHandle.nullDevice
        resetting = true
        process.terminationHandler = { [weak self] task in
            DispatchQueue.main.async { self?.finishReset(item, success: task.terminationStatus == 0) }
        }
        do { try process.run() }
        catch { finishReset(item, success: false) }
    }

    private func finishReset(_ item: Access, success: Bool) {
        resetting = false
        if success {
            requested.remove(item)
            if item == .screen { helperScreenBlocked = false }
            if item == .control { helperControl = nil }
            focus = item
        }
        refresh()
        notice = success ? String(localized: "Permission reset. Choose Allow to request access again.") :
            String(localized: "Reset failed. Open System Settings to review the entry.")
    }

    func openSettings(_ access: Access) {
        if !NSWorkspace.shared.open(access.settings) {
            NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/System Settings.app"))
        }
    }

    func act(_ access: Access) {
        guard canRequest(access) else { openSettings(access); return }
        notice = nil
        requested.insert(access)
        focus = access
        switch access {
        case .screen: _ = CGRequestScreenCaptureAccess()
        case .control:
            if role == .sender { _ = CGRequestPostEventAccess() }
            else {
                let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
                _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
            }
        case .monitor: _ = CGRequestListenEventAccess()
        case .camera, .microphone:
            AVCaptureDevice.requestAccess(for: access == .camera ? .video : .audio) { [weak self] _ in
                DispatchQueue.main.async { self?.refresh() }
            }
        case .network: break
        }
        refresh()
    }

    func reopen() {
        let config = NSWorkspace.OpenConfiguration()
        config.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: config) { app, error in
            DispatchQueue.main.async {
                if let error { NSAlert(error: error).runModal() }
                else if let app, app.processIdentifier != getpid() { NSApp.terminate(nil) }
            }
        }
    }
}
