import SwiftUI

/// General page group: chat and dictation switches (`pengu.pref.chatEnabled`, `pengu.pref.dictationEnabled`).
struct ChatSettingsSection: View {
    @AppStorage(ChatPrefs.chatKey) private var chatEnabled = true
    @AppStorage(ChatPrefs.dictationKey) private var dictationEnabled = true

    var body: some View {
        PanelGroup {
            Label("Chat", systemImage: "bubble.left.and.bubble.right").font(.system(size: 13, weight: .semibold))
            Toggle("Chat with Pengu (uses your Claude Code login)", isOn: $chatEnabled)
                .onChange(of: chatEnabled) { _, on in if !on { ChatCardController.shared.hide() } }
            Toggle("Dictation (microphone button, Apple speech recognition)", isOn: $dictationEnabled)
                .disabled(!chatEnabled)
            Text("Chat runs the `claude` command on this Mac, read-only. Dropping a file on Pengu adds its path to the chat box; Pengu never reads the file itself.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }
}
