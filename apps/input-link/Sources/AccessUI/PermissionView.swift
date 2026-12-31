import SwiftUI

struct PermissionView: View {
    @ObservedObject var model: Permissions
    @State private var help = false
    @State private var reset: Access?
    @State private var confirmRestart = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.role == .sender ? String(localized: "ACV · Sending Mac") :
                            String(localized: "ACV Receiver · iMac")).font(.title2.bold())
                    Text(Bundle.main.bundlePath).font(.callout).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle).textSelection(.enabled)
                }
                Spacer()
                Button(String(localized: "Show in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
                }
            }
            let display = model.items.filter { $0 == .screen || $0 == .network }
            if !display.isEmpty {
                group(display, String(localized: "Display connection"))
            }
            group(model.items.filter { $0 != .screen && $0 != .network },
                  String(localized: "Optional features"))
            DisclosureGroup(isExpanded: $help) {
                Text(String(localized: "In Privacy & Security, enable the app shown above. If it’s already on, quit and reopen it. If an old entry remains, remove only that entry with − and add the current app with + where available."))
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 4)
                if !model.resettable.isEmpty {
                    Menu(String(localized: "Reset one permission…")) {
                        ForEach(model.resettable) { item in
                            Button(item.title) { reset = item }
                        }
                    }.fixedSize().disabled(model.resetting)
                }
            } label: {
                Text(String(localized: "Still blocked after an update?"))
            }
            if let notice = model.notice {
                Text(notice).font(.callout)
            } else if let item = model.focus, model.checks[item] == .off, !model.canRequest(item) {
                Text(String(localized: "Open Settings and turn on the app above. If it’s already on, choose Quit & Reopen."))
                    .font(.callout).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            HStack {
                Button { model.refresh() } label: {
                    Label(String(localized: "Check Again"), systemImage: "arrow.clockwise")
                }
                Spacer()
                Button(String(localized: "Quit & Reopen")) { confirmRestart = true }
                    .confirmationDialog(String(localized: "Restarting briefly disconnects the display and stops sharing."),
                                        isPresented: $confirmRestart, titleVisibility: .visible) {
                        Button(String(localized: "Quit & Reopen")) { model.reopen() }
                    }
            }
        }
        .alert(item: $reset) { item in
            Alert(title: Text(String(localized: "Reset") + " · " + item.title),
                  message: Text(String(localized: "This clears only the selected permission for this app, including older copies with the same identifier. You’ll need to allow it again.")),
                  primaryButton: .destructive(Text(String(localized: "Reset"))) { model.reset(item) },
                  secondaryButton: .cancel())
        }
        .padding(20)
        .frame(width: 610)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func group(_ items: [Access], _ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.headline)
            VStack(spacing: 0) {
                ForEach(items) { item in
                    if item != items.first { Divider().padding(.leading, 46) }
                    row(item)
                }
            }
            .background(.background, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
        }
    }

    private func row(_ access: Access) -> some View {
        let check = model.checks[access] ?? .unknown
        let ready = check == .ready || check == .connected
        let attention = !ready && (access == model.focus || access == .screen)
        return HStack(spacing: 10) {
            Image(systemName: access.symbol).font(.title3).frame(width: 24)
                .foregroundStyle(attention ? Color.orange : Color.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(access.title).fontWeight(.medium)
                Text(access == .network && check == .unknown
                     ? String(localized: "Check the cable and open ACV on both Macs. If still disconnected, check Local Network in Settings.")
                     : access.detail(model.role)).font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 2)
            Label(check.label, systemImage: ready ? "checkmark.circle.fill" :
                    (attention ? "exclamationmark.circle.fill" : "circle"))
                .foregroundStyle(ready ? Color.green : (attention ? Color.orange : Color.secondary))
                .font(.callout.weight(.medium)).fixedSize()
            if !ready && check != .restricted {
                if model.canRequest(access) {
                    Button(String(localized: "Allow")) { model.act(access) }
                        .buttonStyle(.borderedProminent)
                }
                Button { model.openSettings(access) } label: {
                    if model.canRequest(access) {
                        Image(systemName: "arrow.up.forward.square")
                    } else {
                        Text(String(localized: "Settings…"))
                    }
                }
                .help(String(localized: "Open System Settings"))
                .accessibilityLabel(String(localized: "Open System Settings") + " · " + access.title)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background(attention ? Color.orange.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 9))
    }
}
