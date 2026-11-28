import SwiftUI

/// The Updates box on the About page. Never installs silently: install is always a button press.
struct UpdatesGroup: View {
    @ObservedObject var updater: UpdateChecker

    private var busy: Bool {
        switch updater.status { case .checking, .downloading, .installing: true; default: false }
    }

    var body: some View {
        PanelGroup {
            Text("Updates").font(.system(size: 13, weight: .semibold))
            HStack {
                Text(updater.versionLine)
                Spacer()
                Text("Last checked: \(UpdateText.lastChecked(updater.lastChecked))").foregroundStyle(.secondary)
            }
            .font(.system(size: 12))

            HStack(spacing: 10) {
                Button("Check for updates") { updater.checkNow() }.disabled(busy)
                if busy { ProgressView().controlSize(.small) }
                Text(statusText).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }

            if case .available(let m) = updater.status {
                if !m.notes.isEmpty {
                    ScrollView { Text(m.notes).font(.system(size: 12)).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled) }
                        .frame(maxHeight: 120)
                        .padding(8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
                }
                HStack {
                    Button("Install and relaunch") { updater.installAndRelaunch() }.keyboardShortcut(.defaultAction)
                    Button("Skip this version") { updater.skipThisVersion() }
                }
            }
            if case .folderNotWritable = updater.status {
                Link("Open the release page", destination: UpdateConstants.releasePage).font(.system(size: 12))
            }
            Toggle("Check automatically", isOn: $updater.autoCheck)
            if updater.canRevert {
                Button("Go back to previous version") { updater.revertToPrevious() }.disabled(busy)
            }
        }
        .onAppear { updater.refreshRevert() }
    }

    private var statusText: String {
        switch updater.status {
        case .idle: ""
        case .checking: "Checking…"
        case .upToDate: "Pengu is up to date."
        case .available(let m): "Version \(m.version) (\(m.build)) is available."
        case .skipped(let m): "Version \(m.version) is skipped. Check manually to see it again."
        case .needsNewerOS(let v): "A newer Pengu needs macOS \(v) or later."
        case .unavailable: "Can't check right now."
        case .offline: "Can't reach the update server."
        case .failed(let s): "Update problem: \(s)"
        case .downloading: "Downloading and verifying…"
        case .installing: "Installing, Pengu will relaunch…"
        case .folderNotWritable: "Move Pengu to /Applications or make the folder writable."
        }
    }
}
