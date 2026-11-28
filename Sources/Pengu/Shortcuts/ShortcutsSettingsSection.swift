import SwiftUI

/// General page group: "Shortcuts" (global hotkeys) with one key recorder per action and a Reset.
struct ShortcutsSettingsSection: View {
    @ObservedObject private var mgr = ShortcutManager.shared

    var body: some View {
        PanelGroup {
            HStack {
                Label("Shortcuts", systemImage: "command").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Reset to defaults") { mgr.resetAll() }
                    .buttonStyle(.link).font(.system(size: 11.5))
            }
            ForEach(ShortcutAction.allCases) { action in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Text(action.title).font(.system(size: 12.5))
                        Spacer()
                        ShortcutRecorderButton(action: action)
                    }
                    if let note = mgr.notes[action] {
                        Text(note).font(.system(size: 11)).foregroundStyle(.orange)
                    }
                }
            }
            Text("Works from any app, no permission needed. Click a box, then press the keys (Esc cancels, Delete clears). Approve and deny only act while a permission card is waiting, and stay off until you record a key.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }
}

private struct ShortcutRecorderButton: View {
    let action: ShortcutAction
    @ObservedObject private var mgr = ShortcutManager.shared

    var body: some View {
        let isRecording = mgr.recording == action
        let combo = mgr.bindings[action]
        HStack(spacing: 4) {
            Button {
                if isRecording { mgr.endRecording() } else { mgr.beginRecording(action) }
            } label: {
                Text(isRecording ? "Press keys…" : (combo?.display ?? "Not set"))
                    .font(.system(size: 12, design: .rounded))
                    .foregroundStyle(isRecording ? Color.accentColor : (combo == nil ? Color.secondary : Color.primary))
                    .frame(minWidth: 96)
            }
            .buttonStyle(.bordered)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.accentColor, lineWidth: isRecording ? 1.5 : 0))
            if combo != nil && !isRecording {
                Button { mgr.clear(action) } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary).help("Clear this shortcut")
            }
        }
    }
}
