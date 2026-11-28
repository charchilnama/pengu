import SwiftUI

/// Recap page group: on/off, the once-a-day card, "Clear recap data" and Reset. Prefs `pengu.pref.recapEnabled`,
/// `pengu.pref.recapDailyCard`; applied live (the recorder and the card read them on every event).
struct RecapSettingsSection: View {
    @AppStorage(RecapPrefs.enabledKey) private var enabled = true
    @AppStorage(RecapPrefs.dailyCardKey) private var dailyCard = true
    @ObservedObject private var recorder = RecapRecorder.shared
    @State private var confirmClear = false

    var body: some View {
        PanelGroup {
            HStack {
                Label("Recap settings", systemImage: "chart.bar.doc.horizontal").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Reset to defaults") { RecapPrefs.reset(); enabled = true; dailyCard = true }
                    .buttonStyle(.link).font(.system(size: 11.5))
            }
            Toggle("Keep a recap of agent activity", isOn: $enabled)
            Toggle("Show Pengu's recap card once a day, on the first interaction in the evening", isOn: $dailyCard)
                .disabled(!enabled)
            HStack {
                Text("\(recorder.eventCount) events stored on this Mac").foregroundStyle(.secondary)
                Spacer()
                Button("Clear recap data…") { confirmClear = true }
                    .disabled(recorder.eventCount == 0)
            }
            .confirmationDialog("Clear all recap data?", isPresented: $confirmClear) {
                Button("Clear recap data", role: .destructive) { recorder.clear() }
            } message: { Text("This deletes the recap file. It cannot be undone.") }
            Text("Privacy: the recap stores only times, counts, durations, tool kinds (read, edit, run...) and project folder names, in ~/Library/Application Support/Pengu/recap.json. It never stores your prompts, Claude's replies, commands, file paths, file contents or secrets, and nothing is sent anywhere or summarised by an AI. Data older than 30 days is dropped automatically.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }
}
