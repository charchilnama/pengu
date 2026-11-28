import SwiftUI

struct AboutPage: View {
    @ObservedObject private var updater = UpdateChecker.shared   // UPDATE
    private var version: String {
        let v = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let b = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "?"
        return "Version \(v) (\(b))"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 72, height: 72)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Pengu").font(.system(size: 24, weight: .bold))
                        Text(version).foregroundStyle(.secondary)
                    }
                }
                PanelGroup {
                    Text("A plush penguin that lives on your desktop, watches your AI coding agents, and lets you approve and answer from a card above it.")
                        .fixedSize(horizontal: false, vertical: true)
                }
                UpdatesGroup(updater: updater)   // UPDATE
                PanelGroup {
                    Text("Credits").font(.system(size: 13, weight: .semibold))
                    Text("Contains code adapted from Coucou by Louis Raillé (MIT license). Coucou's name, its Mochi character, icon and sounds are not used.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(22)
        }
    }
}
