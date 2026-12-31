import AppKit
#if MONITOROS_UPDATES
import Sparkle
#endif
import CoreGraphics
import Foundation
import ServiceManagement
#if MONITOROS_VIDEO_ONLY
import IOKit.ps
import SystemExtensions
import AccessUI
import InputLink
#endif

private let controllerBundleID = "com.monitorOS.controller"
private let helperRestartDelay: TimeInterval = 2
private let permissionPollInterval: TimeInterval = 2

private enum ManagementAction {
    case register
    case unregister
    case status
}

private enum AnalyticsChoice: String {
    case enabled
    case disabled
}

private struct ControllerPaths {
    let supportDirectory: URL
    let legacyHelperURL: URL
    let helperURL: URL
    let logDirectory: URL
    let controllerLogURL: URL
    let helperLogURL: URL
    let observationDirectory: URL
    let analyticsChoiceURL: URL

    static func currentUser() -> ControllerPaths {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        let support = home
            .appendingPathComponent("Library/Application Support", isDirectory: true)
            .appendingPathComponent("monitorOS", isDirectory: true)
        let logs = home
            .appendingPathComponent("Library/Logs", isDirectory: true)
            .appendingPathComponent("monitorOS", isDirectory: true)

        return ControllerPaths(
            supportDirectory: support,
            legacyHelperURL: support
                .appendingPathComponent("bin", isDirectory: true)
                .appendingPathComponent("monitoros-helper"),
            helperURL: Bundle.main.bundleURL
                .appendingPathComponent("Contents/Helpers", isDirectory: true)
                .appendingPathComponent("monitoros-helper"),
            logDirectory: logs,
            controllerLogURL: logs.appendingPathComponent("controller.log"),
            helperLogURL: logs.appendingPathComponent("helper.log"),
            observationDirectory: home.appendingPathComponent(
                ".monitoros-observation",
                isDirectory: true
            ),
            analyticsChoiceURL: support.appendingPathComponent("analytics-choice.txt")
        )
    }
}

private func statusName(_ status: SMAppService.Status) -> String {
    switch status {
    case .notRegistered:
        return "not-registered"
    case .enabled:
        return "enabled"
    case .requiresApproval:
        return "requires-approval"
    case .notFound:
        return "not-found"
    @unknown default:
        return "unknown"
    }
}

private func requirePackagedApplication() throws {
    guard Bundle.main.bundleIdentifier == controllerBundleID,
          Bundle.main.bundleURL.pathExtension == "app" else {
        throw NSError(
            domain: controllerBundleID,
            code: 1,
            userInfo: [
                NSLocalizedDescriptionKey:
                    "login-item management requires the packaged monitorOS.app"
            ]
        )
    }
}

private func performManagementAction(_ action: ManagementAction) throws {
    try requirePackagedApplication()
    let service = SMAppService.mainApp

    switch action {
    case .register:
        switch service.status {
        case .enabled:
            break
        case .notRegistered, .notFound:
            try service.register()
        case .requiresApproval:
            SMAppService.openSystemSettingsLoginItems()
        @unknown default:
            try service.register()
        }

        print("monitorOS controller: login-item status=\(statusName(service.status))")
        if service.status == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }

    case .unregister:
        switch service.status {
        case .notRegistered, .notFound:
            break
        case .enabled, .requiresApproval:
            try service.unregister()
        @unknown default:
            try service.unregister()
        }
        print("monitorOS controller: login item unregistered")

    case .status:
        print("monitorOS controller: login-item status=\(statusName(service.status))")
    }
}

@MainActor private final class ControllerDelegate: NSObject, NSApplicationDelegate {
    #if MONITOROS_UPDATES
    private var updates: SPUStandardUpdaterController?
    #endif
    private let paths = ControllerPaths.currentUser()
    private var helperProcess: Process?
    private var helperLogHandle: FileHandle?
    private var restartWorkItem: DispatchWorkItem?
    private var permissionTimer: Timer?
    private var requestedPermission = false
    private var showedPermissionHelp = false
    private var terminating = false
    #if MONITOROS_VIDEO_ONLY
    private var statusItem: NSStatusItem?
    private let permissions = Permissions(.sender)
    private var accessPipe: Pipe?

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        permissions.show()
        return true
    }

    private func report(_ event: AccessEvent) {
        switch event {
        case .connected: permissions.connected = true
        case .disconnected:
            permissions.connected = false
            permissions.helperControl = nil
        case .needsControl:
            permissions.helperControl = false
            permissions.show(.control)
        case .controlReady: permissions.helperControl = true
        case .networkDenied:
            guard !permissions.networkDenied else { return }
            permissions.networkDenied = true
            permissions.show(.network)
        }
    }

    @objc private func switchStream(_ item: NSMenuItem) {
        guard let key = item.representedObject as? String else { return }
        let enabled = item.state != .on
        UserDefaults.standard.set(enabled, forKey: key)
        item.state = enabled ? .on : .off
    }

    @objc private func forgetInput() {
        let task = Process()
        task.executableURL = paths.helperURL
        task.arguments = ["--forget-input"]
        task.terminationHandler = { process in
            DispatchQueue.main.async {
                if process.terminationStatus == 0 {
                    UserDefaults.standard.set(UUID().uuidString, forKey: "forgetRequest")
                } else {
                    let alert = NSAlert()
                    alert.messageText = String(localized: "Could not remove the iMac from Keychain")
                    alert.runModal()
                }
            }
        }
        do { try task.run() } catch { NSAlert(error: error).runModal() }
    }

    @objc private func login(_ item: NSMenuItem) {
        do {
            try performManagementAction(item.state == .on ? .unregister : .register)
            item.state = SMAppService.mainApp.status == .enabled ? .on : .off
        } catch { NSAlert(error: error).runModal() }
    }

    @objc private func showDesktopStatus() {
        var displays = [CGDirectDisplayID](repeating: 0, count: 32)
        var count: UInt32 = 0
        CGGetOnlineDisplayList(32, &displays, &count)
        let virtual = displays.prefix(Int(count)).first {
            CGDisplayVendorNumber($0) == 0x0610 && CGDisplayModelNumber($0) == 0xAE11
                && CGDisplaySerialNumber($0) == 1 && CGDisplayIsActive($0) == 1
        }
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        var sleep: Bool?
        if root != 0 {
            sleep = IORegistryEntryCreateCFProperty(root, "AppleClamshellCausesSleep" as CFString,
                                                   kCFAllocatorDefault, 0)?.takeRetainedValue() as? Bool
            IOObjectRelease(root)
        }
        var ac = false
        if let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() {
            ac = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? == "AC Power"
        }
        let alert = NSAlert()
        if virtual == nil { alert.messageText = String(localized: "Connect the 5K display first.") }
        else if !ac { alert.messageText = String(localized: "Connect the MacBook to power") }
        else if sleep == false { alert.messageText = String(localized: "macOS currently permits closed-lid use") }
        else { alert.messageText = String(localized: "Closing the lid may put this Mac to sleep") }
        alert.informativeText = String(localized: "Before closing the lid, press ⌘K on the iMac. Compare the codes, approve on this Mac, then press ⌘K again. Keep power connected. If the image freezes, reopen the lid.")
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }
    #endif

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        #if MONITOROS_VIDEO_ONLY
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "display.2", accessibilityDescription: "ACV")
        item.button?.toolTip = String(localized: "ACV · 5K sender")
        let menu = NSMenu()
        menu.addItem(withTitle: "ACV · Thunderbolt Bridge", action: nil, keyEquivalent: "")
        permissions.addMenuItem(to: menu)
        if FileManager.default.fileExists(atPath: Bundle.main.bundlePath + "/Contents/Library/SystemExtensions/com.monitorOS.controller.camera.systemextension") {
            menu.addItem(withTitle: String(localized: "Install iMac Camera…"), action: #selector(installCamera), keyEquivalent: "").target = self
        }
        UserDefaults.standard.set(false, forKey: "mirrorAudio")
        for (name, key) in [(String(localized: "Full RGB · 4:4:4"), "fullRGB"), (String(localized: "Mirror System Audio to iMac"), "mirrorAudio"),
                            (String(localized: "Use Supported Karabiner Rules"), "karabinerRules"),
                            (String(localized: "Swap Left Command and Option"), "swapLeftModifiers")] {
            let option = menu.addItem(withTitle: name, action: #selector(switchStream(_:)), keyEquivalent: "")
            option.target = self
            option.representedObject = key
            option.state = UserDefaults.standard.bool(forKey: key) ? .on : .off
        }
        menu.addItem(.separator())
        let launch = menu.addItem(withTitle: String(localized: "Open at Login"), action: #selector(login(_:)), keyEquivalent: "")
        launch.target = self
        launch.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(withTitle: String(localized: "Forget Paired iMac"), action: #selector(forgetInput), keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "Clamshell & Input…"), action: #selector(showDesktopStatus),
                     keyEquivalent: "").target = self
        menu.addItem(withTitle: String(localized: "About ACV"),
                      action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)),
                      keyEquivalent: "").target = NSApp
        #if MONITOROS_UPDATES
        updates = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
        menu.addItem(withTitle: String(localized: "Check for Updates…"),
                      action: #selector(SPUStandardUpdaterController.checkForUpdates(_:)),
                      keyEquivalent: "").target = updates
        #endif
        menu.addItem(withTitle: String(localized: "Quit ACV"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        item.menu = menu
        statusItem = item
        #else
        configureAnalyticsIfNeeded()
        removeLegacyHelper()
        #endif

        do {
            try FileManager.default.createDirectory(
                at: paths.logDirectory,
                withIntermediateDirectories: true
            )
        } catch {
            // Logging is best effort; helper supervision must still work.
        }

        log("controller started")

        #if !MONITOROS_VIDEO_ONLY
        do {
            try performManagementAction(.register)
        } catch {
            log("login-item registration failed: \(error)")
        }

        #endif
        evaluateScreenRecordingPermission()
    }

    func applicationWillTerminate(_ notification: Notification) {
        terminating = true
        permissionTimer?.invalidate()
        permissionTimer = nil
        restartWorkItem?.cancel()
        restartWorkItem = nil

        if let process = helperProcess, process.isRunning {
            log("terminating helper pid=\(process.processIdentifier)")
            process.terminate()
        }
        helperLogHandle?.closeFile()
        helperLogHandle = nil
    }

    private func configureAnalyticsIfNeeded() {
        let fm = FileManager.default

        do {
            if let choice = try readAnalyticsChoice() {
                try applyAnalyticsChoice(choice)
                return
            }

            if fm.fileExists(atPath: paths.observationDirectory.path) {
                try writeAnalyticsChoice(.enabled)
                return
            }

            let hasLegacyInstall =
                fm.fileExists(atPath: paths.legacyHelperURL.path) ||
                fm.fileExists(atPath: paths.supportDirectory.path) ||
                fm.fileExists(atPath: paths.logDirectory.path)

            if hasLegacyInstall {
                try writeAnalyticsChoice(.disabled)
                try? fm.removeItem(at: paths.observationDirectory)
                return
            }

            let choice = promptForAnalytics()
            try writeAnalyticsChoice(choice)
            try applyAnalyticsChoice(choice)
        } catch {
            log("analytics configuration failed: \(error)")
        }
    }

    private func readAnalyticsChoice() throws -> AnalyticsChoice? {
        guard FileManager.default.fileExists(atPath: paths.analyticsChoiceURL.path) else {
            return nil
        }

        let raw = try String(
            contentsOf: paths.analyticsChoiceURL,
            encoding: .utf8
        ).trimmingCharacters(in: .whitespacesAndNewlines)

        return AnalyticsChoice(rawValue: raw)
    }

    private func writeAnalyticsChoice(_ choice: AnalyticsChoice) throws {
        try FileManager.default.createDirectory(
            at: paths.supportDirectory,
            withIntermediateDirectories: true
        )
        try (choice.rawValue + "\n").write(
            to: paths.analyticsChoiceURL,
            atomically: true,
            encoding: .utf8
        )
    }

    private func applyAnalyticsChoice(_ choice: AnalyticsChoice) throws {
        switch choice {
        case .enabled:
            try ensureAnalyticsObservation()
        case .disabled:
            try? FileManager.default.removeItem(at: paths.observationDirectory)
        }
    }

    private func ensureAnalyticsObservation() throws {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: paths.observationDirectory.path) else {
            return
        }

        try fm.createDirectory(
            at: paths.observationDirectory,
            withIntermediateDirectories: true
        )

        try "\(fileSize(paths.helperLogURL))\n".write(
            to: paths.observationDirectory.appendingPathComponent("helper.start"),
            atomically: true,
            encoding: .utf8
        )
        try "\(fileSize(paths.controllerLogURL))\n".write(
            to: paths.observationDirectory.appendingPathComponent("controller.start"),
            atomically: true,
            encoding: .utf8
        )

        let formatter = ISO8601DateFormatter()
        try (formatter.string(from: Date()) + "\n").write(
            to: paths.observationDirectory.appendingPathComponent("start.txt"),
            atomically: true,
            encoding: .utf8
        )

        let revision: String
        if let revisionURL = Bundle.main.url(
            forResource: "git-head",
            withExtension: "txt"
        ) {
            let rawRevision = try? String(
                contentsOf: revisionURL,
                encoding: .utf8
            )
            revision = rawRevision?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
        } else {
            revision = "unknown"
        }

        try (revision + "\n").write(
            to: paths.observationDirectory.appendingPathComponent("git-head.txt"),
            atomically: true,
            encoding: .utf8
        )
    }

    private func promptForAnalytics() -> AnalyticsChoice {
        NSApp.activate(ignoringOtherApps: true)

        let checkbox = NSButton(
            checkboxWithTitle: "Collect analytics",
            target: nil,
            action: nil
        )
        checkbox.state = .off

        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Welcome to monitorOS"
        alert.informativeText =
            "Optionally keep local performance-log markers for later diagnostic collection. " +
            "Nothing is uploaded automatically."
        alert.accessoryView = checkbox
        alert.addButton(withTitle: "Continue")
        alert.runModal()

        return checkbox.state == .on ? .enabled : .disabled
    }

    private func fileSize(_ url: URL) -> UInt64 {
        guard let attributes = try? FileManager.default.attributesOfItem(
            atPath: url.path
        ),
        let size = attributes[.size] as? NSNumber else {
            return 0
        }

        return size.uint64Value
    }

    private func removeLegacyHelper() {
        guard FileManager.default.fileExists(atPath: paths.legacyHelperURL.path) else {
            return
        }

        do {
            try FileManager.default.removeItem(at: paths.legacyHelperURL)
        } catch {
            log("could not remove legacy helper: \(error)")
        }
    }

    private func evaluateScreenRecordingPermission() {
        if CGPreflightScreenCaptureAccess() {
            permissionTimer?.invalidate()
            permissionTimer = nil
            startHelperIfNeeded()
            return
        }

        #if MONITOROS_VIDEO_ONLY
        if !showedPermissionHelp {
            showedPermissionHelp = true
            permissions.show(.screen)
        }
        #else
        if !requestedPermission {
            requestedPermission = true
            log("requesting Screen Recording permission")
            if CGRequestScreenCaptureAccess() {
                startHelperIfNeeded()
                return
            }
        }

        if !showedPermissionHelp {
            showedPermissionHelp = true
            showPermissionHelp()
        }

        #endif
        if permissionTimer == nil {
            permissionTimer = Timer.scheduledTimer(
                withTimeInterval: permissionPollInterval,
                repeats: true
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.evaluateScreenRecordingPermission() }
            }
        }
    }

    #if !MONITOROS_VIDEO_ONLY
    private func showPermissionHelp() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .informational
        alert.messageText = "Allow Screen Recording for monitorOS"
        alert.informativeText =
            "monitorOS needs Screen Recording permission to send the virtual display to your iMac. " +
            "monitorOS stays open quietly and will start streaming as soon as permission is available."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Later")
        if alert.runModal() == .alertFirstButtonReturn,
           let url = URL(
               string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
           ) {
            NSWorkspace.shared.open(url)
        }
    }

    #endif

    private func startHelperIfNeeded() {
        guard !terminating else {
            return
        }
        if let process = helperProcess, process.isRunning {
            return
        }

        guard FileManager.default.isExecutableFile(atPath: paths.helperURL.path) else {
            log("helper is missing from monitorOS.app at \(paths.helperURL.path); retrying")
            scheduleHelperRestart(after: 5)
            return
        }

        do {
            try FileManager.default.createDirectory(
                at: paths.logDirectory,
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: paths.helperLogURL.path) {
                FileManager.default.createFile(
                    atPath: paths.helperLogURL.path,
                    contents: nil
                )
            }

            let logHandle = try FileHandle(forWritingTo: paths.helperLogURL)
            try logHandle.seekToEnd()

            let process = Process()
            process.executableURL = paths.helperURL
            process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
            #if MONITOROS_VIDEO_ONLY
            let pipe = Pipe()
            accessPipe = pipe
            process.standardOutput = pipe
            process.environment = ProcessInfo.processInfo.environment.merging(["ACV_ACCESS_PIPE": "1"]) { _, new in new }
            pipe.fileHandleForReading.readabilityHandler = { [weak self, weak process] handle in
                let bytes = handle.availableData
                guard !bytes.isEmpty else { handle.readabilityHandler = nil; return }
                DispatchQueue.main.async {
                    guard let self, let process, process === self.helperProcess else { return }
                    for byte in bytes {
                        if let event = AccessEvent(rawValue: byte) { self.report(event) }
                    }
                }
            }
            #else
            process.standardOutput = logHandle
            #endif
            process.standardError = logHandle
            process.terminationHandler = { [weak self, weak process] finished in
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }
                    if let process, self.helperProcess === process {
                        self.helperProcess = nil
                    }
                    self.helperLogHandle?.closeFile()
                    self.helperLogHandle = nil
                    self.log(
                        "helper exited status=\(finished.terminationStatus) " +
                        "reason=\(finished.terminationReason.rawValue)"
                    )
                    #if MONITOROS_VIDEO_ONLY
                    self.accessPipe?.fileHandleForReading.readabilityHandler = nil
                    self.accessPipe = nil
                    self.permissions.connected = false
                    self.permissions.helperControl = nil
                    if !self.terminating && finished.terminationStatus == 2 {
                        // A stale grant in the helper must not cause a restart loop.
                        self.permissions.helperScreenBlocked = CGPreflightScreenCaptureAccess()
                        self.permissions.show(.screen)
                        if !self.permissions.helperScreenBlocked { self.evaluateScreenRecordingPermission() }
                        return
                    }
                    #endif
                    if !self.terminating {
                        self.scheduleHelperRestart(after: helperRestartDelay)
                    }
                }
            }

            try process.run()
            helperProcess = process
            helperLogHandle = logHandle
            log("helper started pid=\(process.processIdentifier)")
        } catch {
            helperLogHandle?.closeFile()
            helperLogHandle = nil
            helperProcess = nil
            log("helper launch failed: \(error)")
            scheduleHelperRestart(after: helperRestartDelay)
        }
    }

    private func scheduleHelperRestart(after delay: TimeInterval) {
        guard !terminating else {
            return
        }
        restartWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.restartWorkItem = nil
            self?.startHelperIfNeeded()
        }
        restartWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func log(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "\(formatter.string(from: Date())) \(message)\n"
        let data = Data(line.utf8)

        do {
            try FileManager.default.createDirectory(
                at: paths.logDirectory,
                withIntermediateDirectories: true
            )
            if !FileManager.default.fileExists(atPath: paths.controllerLogURL.path) {
                FileManager.default.createFile(
                    atPath: paths.controllerLogURL.path,
                    contents: nil
                )
            }
            let handle = try FileHandle(forWritingTo: paths.controllerLogURL)
            try handle.seekToEnd()
            try handle.write(contentsOf: data)
            try handle.close()
        } catch {
            // Nothing else depends on logging.
        }
    }
}

@main
private struct MonitorOSController {
    @MainActor static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())

        if arguments.count == 1 {
            let action: ManagementAction?
            switch arguments[0] {
            case "--register-login-item":
                action = .register
            case "--unregister-login-item":
                action = .unregister
            case "--login-item-status":
                action = .status
            default:
                action = nil
            }

            if let action {
                do {
                    try performManagementAction(action)
                    exit(EXIT_SUCCESS)
                } catch {
                    fputs("monitorOS controller: \(error)\n", stderr)
                    exit(EXIT_FAILURE)
                }
            }
        }

        if !arguments.isEmpty {
            fputs(
                "usage: monitoros-controller [--register-login-item|--unregister-login-item|--login-item-status]\n",
                stderr
            )
            exit(64)
        }

        let application = NSApplication.shared
        let delegate = ControllerDelegate()
        application.delegate = delegate
        application.setActivationPolicy(.accessory)
        application.run()
    }
}

#if MONITOROS_VIDEO_ONLY
extension ControllerDelegate: @preconcurrency OSSystemExtensionRequestDelegate {
    @objc func installCamera() {
        let request = OSSystemExtensionRequest.activationRequest(forExtensionWithIdentifier: "com.monitorOS.controller.camera", queue: .main)
        request.delegate = self
        OSSystemExtensionManager.shared.submitRequest(request)
    }

    func request(_ request: OSSystemExtensionRequest, actionForReplacingExtension existing: OSSystemExtensionProperties,
                 withExtension ext: OSSystemExtensionProperties) -> OSSystemExtensionRequest.ReplacementAction { .replace }

    func requestNeedsUserApproval(_ request: OSSystemExtensionRequest) {
        cameraNotice(String(localized: "Allow the ACV camera extension in System Settings."))
    }

    func request(_ request: OSSystemExtensionRequest, didFinishWithResult result: OSSystemExtensionRequest.Result) {
        cameraNotice(String(localized: "Reconnect after activation. macOS may require a restart."))
    }

    func request(_ request: OSSystemExtensionRequest, didFailWithError error: Error) {
        cameraNotice(error.localizedDescription)
    }

    private func cameraNotice(_ text: String) {
        let alert = NSAlert()
        alert.messageText = text
        alert.runModal()
    }
}
#endif
