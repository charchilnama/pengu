import AVFoundation
import Combine
import Foundation
import Speech

/// Voice to text with Apple Speech (on-device where the Mac supports it). Fills the chat input; nothing is sent
/// until the user presses send.
@MainActor
final class Dictation: ObservableObject {
    enum State: Equatable {
        case idle
        case listening
        /// Permission denied or speech not available: the text is shown under the input.
        case problem(String)
    }

    @Published private(set) var state: State = .idle
    var isListening: Bool { state == .listening }

    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var base = ""
    /// Called with the full input text (typed text + spoken so far) on every partial result.
    private var onText: ((String) -> Void)?
    private var session = 0

    func toggle(currentText: String, onText: @escaping (String) -> Void) {
        if isListening { stop() } else { Task { await start(currentText: currentText, onText: onText) } }
    }

    func stop() {
        session += 1
        engine?.stop()
        engine?.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        task?.cancel()
        engine = nil; request = nil; task = nil
        if state == .listening { state = .idle }
    }

    private func start(currentText: String, onText: @escaping (String) -> Void) async {
        guard ChatPrefs.dictationEnabled() else { return }
        let speechStatus = await Self.requestSpeech()
        guard speechStatus == .authorized else {
            state = .problem(speechStatus == .denied || speechStatus == .restricted
                             ? "Speech recognition is off for Pengu. Turn it on in System Settings > Privacy & Security > Speech Recognition."
                             : "Speech recognition is not available right now.")
            return
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            state = .problem("The microphone is off for Pengu. Turn it on in System Settings > Privacy & Security > Microphone.")
            return
        }
        guard let rec = SFSpeechRecognizer(locale: Locale.current) ?? SFSpeechRecognizer(), rec.isAvailable else {
            state = .problem("Speech recognition is not available for this language.")
            return
        }
        stop()
        recognizer = rec
        base = currentText
        self.onText = onText
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.shouldReportPartialResults = true
        if rec.supportsOnDeviceRecognition { req.requiresOnDeviceRecognition = true }
        let eng = AVAudioEngine()
        let input = eng.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            state = .problem("No microphone input found.")
            return
        }
        Self.installTap(on: input, format: format, request: req)
        eng.prepare()
        do { try eng.start() } catch {
            input.removeTap(onBus: 0)
            state = .problem("Could not start the microphone: \(error.localizedDescription)")
            return
        }
        engine = eng
        request = req
        session += 1
        let mySession = session
        task = Self.startTask(rec, req) { [weak self] text, done in
            Task { @MainActor [weak self] in
                guard let self, self.session == mySession else { return }
                if let text { self.onText?(ChatLogic.mergeDictation(base: self.base, spoken: text)) }
                if done { self.stop() }
            }
        }
        state = .listening
    }

    /// Nonisolated on purpose: the tap block runs on the audio thread and must not inherit the main actor.
    private nonisolated static func installTap(on input: AVAudioInputNode, format: AVAudioFormat, request: SFSpeechAudioBufferRecognitionRequest) {
        nonisolated(unsafe) let req = request
        input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in req.append(buffer) }
    }

    /// Nonisolated on purpose: Speech calls the handler on its own queue.
    private nonisolated static func startTask(_ rec: SFSpeechRecognizer, _ req: SFSpeechAudioBufferRecognitionRequest,
                                              handler: @escaping @Sendable (String?, Bool) -> Void) -> SFSpeechRecognitionTask {
        rec.recognitionTask(with: req) { result, error in
            handler(result?.bestTranscription.formattedString, (result?.isFinal ?? false) || error != nil)
        }
    }

    private nonisolated static func requestSpeech() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        if current != .notDetermined { return current }
        return await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0) }
        }
    }
}
