import SwiftUI
import AppKit

struct GeneralPage: View {
    @ObservedObject private var settings = PenguSettings.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "General")
                PanelGroup {
                    Toggle("Launch Pengu at login", isOn: Binding(get: { settings.launchAtLogin }, set: { settings.launchAtLogin = $0 }))
                    Toggle("Open this panel when Pengu starts", isOn: $settings.openPanelAtLaunch)
                }
                ChatSettingsSection()
                MusicSettingsSection()
                SoundSettingsSection()   // SOUNDS
                ShortcutsSettingsSection()   // SHORTCUTS (Shortcuts/)
                PetEffectsSection()
                PetWindowSection()
                PetQualitySection()
                PanelGroup {
                    Label("Logs", systemImage: "doc.text").font(.system(size: 13, weight: .semibold))
                    HStack {
                        Text("~/Library/Logs/Pengu/pengu.log").font(.system(size: 12, design: .monospaced)).foregroundStyle(.secondary)
                        Spacer()
                        Button("Show in Finder") {
                            let url = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
                                .appendingPathComponent("Logs/Pengu")
                            NSWorkspace.shared.open(url)
                        }
                    }
                }
            }
            .padding(22)
        }
    }
}
