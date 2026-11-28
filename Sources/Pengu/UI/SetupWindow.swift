import AppKit
import SwiftUI

// "Connect <agent>…" window (Claude Code, Codex, Antigravity). The only place that writes the real agent config
// files, and only when a button is clicked after the preview has been shown.

enum ConnectorKind: String, CaseIterable { case claude, codex, antigravity }

/// What the window needs from an installer, so one flow serves every agent. Built from the real installers, no I/O until called.
struct Connector {
    struct Report { var status: HookInstaller.Status; var coucouPresent = false; var warnings: [String] = [] }
    struct Preview {
        var isInstall: Bool
        var mergedText: String
        var diff: [HookInstaller.DiffLine]
        var hasChanges: Bool
        var willCreateFile: Bool
        var apply: () throws -> (backup: URL?, created: Bool)
    }
    var name: String
    var fileName: String
    var path: String
    var report: () throws -> Report
    var preview: (_ install: Bool) throws -> Preview
    /// Shown after a successful install.
    var installedNote: String
    /// Optional on/off option (Antigravity: approve from Pengu).
    var option: (title: String, help: String)?

    static func make(_ kind: ConnectorKind, option on: Bool = false) -> Connector {
        switch kind {
        case .claude:
            let i = HookInstaller.standard()
            return Connector(
                name: "Claude Code", fileName: "settings.json", path: i.settingsURL.path,
                report: { let r = try i.report(); return Report(status: r.status, coucouPresent: r.coucouPresent) },
                preview: { install in
                    let p = try i.preview(install ? .install : .uninstall)
                    return Preview(isInstall: install, mergedText: p.mergedText, diff: p.diff, hasChanges: p.hasChanges,
                                   willCreateFile: p.willCreateFile, apply: { let r = try i.apply(p); return (r.backup, r.createdFile) })
                },
                installedNote: "Pengu is connected to Claude Code. Restart running Claude Code sessions to pick it up.", option: nil)
        case .codex:
            let i = CodexInstaller.standard()
            return Connector(
                name: "Codex", fileName: "hooks.json", path: i.hooksURL.path,
                report: {
                    let r = try i.report()
                    var w: [String] = []
                    if r.hooksDisabledInConfig { w.append("Hooks are switched off in Codex's config.toml ([features] hooks = false), so Codex ignores every hook.") }
                    if r.status != .notConnected && r.unreviewedCount > 0 { w.append("Open /hooks in Codex and trust the Pengu entries. Codex does not run a new hook until you do.") }
                    if !r.duplicateSources.isEmpty { w.append("Pengu hooks are also defined in \(r.duplicateSources.joined(separator: ", ")). Codex will run them twice, so each event may fire two times. Remove the Pengu entries from those places and keep only \((i.hooksURL.path as NSString).abbreviatingWithTildeInPath).") }
                    return Report(status: r.status, warnings: w)
                },
                preview: { install in
                    let p = try i.preview(install ? .install : .uninstall)
                    return Preview(isInstall: install, mergedText: p.mergedText, diff: p.diff, hasChanges: p.hasChanges,
                                   willCreateFile: p.willCreateFile, apply: { let r = try i.apply(p); return (r.backup, r.createdFile) })
                },
                installedNote: "Pengu's hooks are added. Now open /hooks in Codex and trust the Pengu entries, then restart running Codex sessions.", option: nil)
        case .antigravity:
            let i = AntigravityInstaller.standard(approvals: on)
            return Connector(
                name: "Antigravity", fileName: "hooks.json", path: i.hooksURL.path,
                report: {
                    let r = try i.report()
                    var w: [String] = []
                    if r.disabled { w.append("Pengu's entry is switched off (\"enabled\": false), so agy ignores it.") }
                    if !r.duplicateSources.isEmpty { w.append("Pengu hooks are also defined in \(r.duplicateSources.joined(separator: ", ")). agy will run them twice. Remove the extra entries and keep only \((i.hooksURL.path as NSString).abbreviatingWithTildeInPath).") }
                    return Report(status: r.status, coucouPresent: r.coucouPresent, warnings: w)
                },
                preview: { install in
                    let p = try i.preview(install ? .install : .uninstall)
                    return Preview(isInstall: install, mergedText: p.mergedText, diff: p.diff, hasChanges: p.hasChanges,
                                   willCreateFile: p.willCreateFile, apply: { let r = try i.apply(p); return (r.backup, r.createdFile) })
                },
                installedNote: "Pengu is connected to Antigravity. Restart running agy sessions to pick it up.",
                option: ("Approve from Pengu (opt-in)", "agy has no permission-request event, so Pengu would gate shell commands and file edits itself: Allow runs the tool without agy's own prompt, even in auto mode. Off = watch only."))
        }
    }
}

@MainActor
final class SetupWindowController {
    static let shared = SetupWindowController()
    private var windows: [ConnectorKind: NSWindow] = [:]
    private var models: [ConnectorKind: SetupModel] = [:]

    func show(_ kind: ConnectorKind = .claude) {
        if let window = windows[kind] {
            models[kind]?.reload()
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            return
        }
        let model = SetupModel(kind: kind)
        let host = NSHostingController(rootView: SetupView(model: model, close: { [weak self] in self?.windows[kind]?.close() }))
        let w = NSWindow(contentViewController: host)
        w.title = "Connect \(model.connector.name)"
        w.styleMask = [.titled, .closable, .resizable]
        w.setContentSize(NSSize(width: 640, height: 600))
        w.minSize = NSSize(width: 520, height: 460)
        w.isReleasedWhenClosed = false
        w.center()
        windows[kind] = w
        models[kind] = model
        model.reload()
        NSApp.activate()
        w.makeKeyAndOrderFront(nil)
    }
}

@MainActor
@Observable
final class SetupModel {
    enum Mode { case connect, remove }

    let kind: ConnectorKind
    var connector: Connector
    var report: Connector.Report?
    var preview: Connector.Preview?
    var mode: Mode = .connect
    var showFullFile = false
    var errorText: String?
    var backupNote: String?
    var doneNote: String?
    /// The agent's optional switch (Antigravity approvals). Changing it rebuilds the preview.
    var optionOn = false { didSet { if oldValue != optionOn { connector = .make(kind, option: optionOn); reload(keepMessages: false) } } }

    init(kind: ConnectorKind) {
        self.kind = kind
        connector = .make(kind)
        // Antigravity: start the switch where the installed hook is, so an existing install does not look outdated.
        if kind == .antigravity, (try? AntigravityInstaller.standard().report())?.approvalsEnabled == true {
            optionOn = true
            connector = .make(kind, option: true)
        }
    }

    var path: String { connector.path }

    /// Read-only: recompute status and the preview for the current mode. Writes nothing.
    func reload(keepMessages: Bool = false) {
        if !keepMessages { errorText = nil; backupNote = nil; doneNote = nil }
        do {
            let r = try connector.report()
            report = r
            if r.status == .notConnected { mode = .connect }
            preview = try connector.preview(mode == .connect)
        } catch {
            report = nil; preview = nil
            errorText = error.localizedDescription
        }
    }

    func startRemove() { mode = .remove; reload() }
    func back() { mode = .connect; reload() }

    /// Called from a button only.
    func confirm() {
        guard let preview else { return }
        do {
            let result = try preview.apply()
            errorText = nil
            backupNote = result.backup.map { "Backup saved: \($0.path)" }
                ?? (result.created ? "\(connector.fileName) did not exist, so there was nothing to back up." : nil)
            doneNote = preview.isInstall ? connector.installedNote : "Pengu's hooks were removed."
            if !preview.isInstall { mode = .connect }
            reload(keepMessages: true)
        } catch {
            errorText = error.localizedDescription
            doneNote = nil
            reload(keepMessages: true)
        }
    }
}

struct SetupView: View {
    @Bindable var model: SetupModel
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if model.report?.coucouPresent == true {
                Label("Coucou is also connected; approvals may be asked twice. Use one app at a time.",
                      systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.report?.warnings ?? [], id: \.self) { w in
                Label(w, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let opt = model.connector.option, model.mode == .connect {
                Toggle(opt.title, isOn: $model.optionOn).help(opt.help)
                Text(opt.help).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            explanation
            previewArea
            if let note = model.doneNote { Label(note, systemImage: "checkmark.circle").foregroundStyle(.green) }
            if let backup = model.backupNote {
                Text(backup).font(.callout).foregroundStyle(.secondary).textSelection(.enabled)
            }
            if let error = model.errorText {
                Label(error, systemImage: "xmark.octagon").foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            buttons
        }
        .padding(20)
        .frame(minWidth: 520, minHeight: 460)
    }

    private var statusText: (String, String, Color) {
        switch model.report?.status {
        case .connected: return ("Connected", "checkmark.circle.fill", .green)
        case .needsUpdate: return ("Needs update", "arrow.triangle.2.circlepath.circle.fill", .orange)
        case .notConnected: return ("Not connected", "circle", .secondary)
        case nil: return ("Unavailable", "exclamationmark.circle", .red)
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image(systemName: statusText.1).foregroundStyle(statusText.2).font(.title2)
            VStack(alignment: .leading, spacing: 2) {
                Text("\(model.connector.name): \(statusText.0)").font(.headline)
                Text(model.path).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
        }
    }

    @ViewBuilder private var explanation: some View {
        if model.mode == .remove {
            Text("Pengu will remove only its own hook entries (commands containing \"pengu-hook\"). Everything else in \(model.connector.fileName) stays as it is. A dated backup is made first. The helper copy in ~/Library/Application Support/Pengu/bin is removed too when no other agent still uses it.")
        } else if model.preview?.willCreateFile == true {
            Text("\(model.connector.fileName) does not exist yet. Pengu will create it with only its hooks, so it can show what your agents are doing and ask you about permissions.")
        } else {
            Text("Pengu will add hooks to \(model.connector.fileName) so it can see what \(model.connector.name) is doing and show permission requests. Your other settings and hooks are kept. A dated backup is made first, and nothing is written until you confirm below.")
        }
    }

    @ViewBuilder private var previewArea: some View {
        if let p = model.preview {
            Picker("", selection: $model.showFullFile) {
                Text("Changes").tag(false)
                Text("Full file after").tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().frame(maxWidth: 260)
            ScrollView([.vertical, .horizontal]) {
                if model.showFullFile {
                    Text(p.mergedText.isEmpty ? "(empty)" : p.mergedText)
                        .font(.system(size: 11, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else if !p.hasChanges {
                    Text("No changes needed.").foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(p.diff) { line in
                            Text(prefix(line.kind) + line.text)
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundStyle(color(line.kind))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(background(line.kind))
                        }
                    }
                    .textSelection(.enabled)
                }
            }
            .padding(8)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color(nsColor: .separatorColor)))
            .frame(maxHeight: .infinity)
        } else {
            Spacer()
        }
    }

    private func prefix(_ k: HookInstaller.DiffLine.Kind) -> String {
        switch k { case .added: "+ "; case .removed: "- "; default: "  " }
    }
    private func color(_ k: HookInstaller.DiffLine.Kind) -> Color {
        switch k { case .added: .green; case .removed: .red; case .gap: .secondary; case .same: .primary }
    }
    private func background(_ k: HookInstaller.DiffLine.Kind) -> Color {
        switch k { case .added: .green.opacity(0.1); case .removed: .red.opacity(0.1); default: .clear }
    }

    private var buttons: some View {
        HStack {
            if model.mode == .remove {
                Button("Back") { model.back() }
            } else if let s = model.report?.status, s != .notConnected {
                Button("Uninstall…") { model.startRemove() }
            }
            Spacer()
            Button("Cancel") { close() }.keyboardShortcut(.cancelAction)
            primaryButton
        }
    }

    @ViewBuilder private var primaryButton: some View {
        let changes = model.preview?.hasChanges == true
        if model.mode == .remove {
            Button("Remove Pengu Hooks") { model.confirm() }
                .disabled(!changes).keyboardShortcut(.defaultAction)
        } else {
            let title = model.report?.status == .needsUpdate ? "Update"
                : (model.preview?.willCreateFile == true ? "Create and Install" : "Install")
            Button(title) { model.confirm() }
                .disabled(!changes || model.report?.status == .connected).keyboardShortcut(.defaultAction)
        }
    }
}
