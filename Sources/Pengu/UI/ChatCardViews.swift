import AppKit
import SwiftUI

/// The chat card: messages, attached paths, text input with dictation and send.
struct ChatCardView: View {
    @ObservedObject var model: ChatModel
    @ObservedObject var dictation: Dictation
    let onClose: () -> Void
    @FocusState private var focused: Bool
    @AppStorage(ChatPrefs.dictationKey) private var dictationEnabled = true

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider().opacity(0.4)
            messageList
            if !model.attachments.isEmpty { attachmentRow }
            if case .problem(let text) = dictation.state {
                Text(text).font(.system(size: 11.5)).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 6)
            }
            inputRow
        }
        .frame(width: ChatCardController.cardSize.width, height: ChatCardController.cardSize.height)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(.regularMaterial))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.primary.opacity(0.12)))
        .shadow(color: .black.opacity(0.25), radius: 10, y: 3)
        .padding(ChatCardController.shadowPad)
        .onAppear { focused = true }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("Chat with Pengu").font(.system(size: 13, weight: .semibold))
            Spacer()
            Button { model.newChat() } label: { Image(systemName: "arrow.counterclockwise") }
                .buttonStyle(.plain).help("New chat").disabled(model.messages.isEmpty && !model.isSending)
            Button(action: onClose) { Image(systemName: "xmark") }.buttonStyle(.plain).help("Close")
        }
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12).padding(.vertical, 9)
    }

    private var messageList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if model.messages.isEmpty {
                        Text("Say hi, ask a question, or drop a file onto me.")
                            .font(.system(size: 12.5)).foregroundStyle(.secondary).padding(.top, 8)
                    }
                    ForEach(model.messages) { m in bubble(m).id(m.id) }
                    if model.isSending && !model.activity.isEmpty {
                        Text(model.activity + "...").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                    }
                    Color.clear.frame(height: 1).id("end")
                }
                .padding(12)
            }
            .onChange(of: model.messages) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
            .onChange(of: model.activity) { _, _ in proxy.scrollTo("end", anchor: .bottom) }
        }
    }

    @ViewBuilder private func bubble(_ m: ChatMessage) -> some View {
        switch m.role {
        case .user:
            VStack(alignment: .trailing, spacing: 4) {
                if !m.text.isEmpty { Text(m.text).textSelection(.enabled) }
                ForEach(m.attachments, id: \.self) { chip($0) }
            }
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.accentColor.opacity(0.22)))
            .frame(maxWidth: .infinity, alignment: .trailing)
        case .assistant:
            Text(m.text).font(.system(size: 13)).textSelection(.enabled)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.07)))
                .frame(maxWidth: .infinity, alignment: .leading)
        case .error:
            Text(m.text).font(.system(size: 12)).foregroundStyle(.red).textSelection(.enabled)
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.red.opacity(0.10)))
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func chip(_ path: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: "paperclip")
            Text((path as NSString).lastPathComponent).lineLimit(1).truncationMode(.middle)
        }
        .font(.system(size: 11)).foregroundStyle(.secondary).help(path)
    }

    private var attachmentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(model.attachments, id: \.self) { p in
                    HStack(spacing: 4) {
                        Image(systemName: "paperclip")
                        Text((p as NSString).lastPathComponent).lineLimit(1)
                        Button { model.removeAttachment(p) } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                    }
                    .font(.system(size: 11)).padding(.horizontal, 8).padding(.vertical, 4)
                    .background(Capsule().fill(Color.primary.opacity(0.1))).help(p)
                }
            }
            .padding(.horizontal, 12).padding(.top, 6)
        }
    }

    private var inputRow: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message Pengu", text: $model.input, axis: .vertical)
                .textFieldStyle(.plain).lineLimit(1...4).font(.system(size: 13))
                .focused($focused)
                .onSubmit { model.send() }
                .padding(.horizontal, 10).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.07)))
            if dictationEnabled {
                Button {
                    dictation.toggle(currentText: model.input) { model.input = $0 }
                } label: {
                    Image(systemName: dictation.isListening ? "mic.fill" : "mic")
                        .foregroundStyle(dictation.isListening ? Color.red : Color.secondary)
                        .frame(width: 24, height: 24)
                }
                .buttonStyle(.plain).help(dictation.isListening ? "Stop dictating" : "Dictate")
            }
            if model.isSending {
                Button { model.cancel() } label: { Image(systemName: "stop.circle.fill").font(.system(size: 22)) }
                    .buttonStyle(.plain).help("Stop")
            } else {
                Button { model.send() } label: { Image(systemName: "arrow.up.circle.fill").font(.system(size: 22)) }
                    .buttonStyle(.plain).disabled(!model.canSend).help("Send")
            }
        }
        .padding(10)
    }
}
