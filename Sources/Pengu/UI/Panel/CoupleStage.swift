import SwiftUI

/// Live two-penguin preview for the Couple page: him (left, bow tie) and her (right, pink fur, hair bow) facing each
/// other, each with its own renderer and brain. Renderers exist only while `CoupleStagePanel` is on screen.
@MainActor
final class CoupleStage: ObservableObject {
    static let shared = CoupleStage()

    /// Title of the step being previewed ("" when idle).
    @Published var caption = ""
    /// True while a preview is running.
    @Published var isPlaying = false

    let him = PenguinStage(role: .him)
    let her = PenguinStage(role: .her)
    private var task: Task<Void, Never>?
    private var onScreen = 0

    init() {
        him.facingRight = true
        her.facingRight = false
    }

    /// Plays the scene's play-steps on the preview pair (walk/chase steps are skipped). Returns false if the id is unknown.
    @discardableResult func preview(episodeID: String) -> Bool {
        guard let ep = CoupleEpisodes.named(episodeID) else { return false }
        stop()
        isPlaying = true
        caption = ep.title
        task = Task { [weak self] in
            await self?.run(ep)
            guard !Task.isCancelled else { return }
            self?.isPlaying = false
            self?.caption = ""
            self?.task = nil
        }
        return true
    }

    /// Stops the preview and shows the idle pair.
    func stop() {
        task?.cancel()
        task = nil
        isPlaying = false
        caption = ""
        him.sitting = false
        her.sitting = false
    }

    private func nap(_ seconds: Double) async {
        try? await Task.sleep(nanoseconds: UInt64(max(0, seconds) * 1_000_000_000))
    }

    private func run(_ ep: CoupleEpisode) async {
        let exists: (String) -> Bool = { ReactionCatalog.named($0) != nil }
        for raw in ep.steps {
            if Task.isCancelled { return }
            var step = raw
            if case .playAt(let b, let s, _) = raw { step = .play(base: b, seconds: s) }
            switch step {
            case .play(let base, let seconds):
                caption = "\(ep.title): \(base)"
                for (stage, role) in [(him, CoupleRole.him), (her, .her)] {
                    guard let n = CoupleLogic.resolveClip(base, role: role, exists: exists) else { continue }
                    // him-left has its partner on the right (plain clip); her has hers on the left ("-l").
                    let name = CoupleLogic.clipName(n, partnerOnRight: role == .him)
                    stage.play(exists(name) ? name : n)
                }
                await nap(seconds + 0.25)
            case .wait(let seconds):
                await nap(seconds)
            case .sit(let seconds):
                caption = "\(ep.title): sitting"
                him.sitting = true; her.sitting = true
                await nap(seconds)
                him.sitting = false; her.sitting = false
            case .playAt: break
            case .toss, .launch:
                caption = "\(ep.title): on the desktop only"
                await nap(0.4)
            case .walkTogether, .chase, .follow, .leaveAlone, .regroup:
                caption = "\(ep.title): walks on the desktop only"
                await nap(0.4)
            case .anger:
                break
            }
        }
    }

    /// Panel appeared / disappeared: renderers are released when the last panel goes away.
    fileprivate func appeared() { onScreen += 1 }
    fileprivate func disappeared() {
        onScreen = max(0, onScreen - 1)
        if onScreen == 0 { stop(); him.release(); her.release() }
    }
}

struct CoupleStagePanel: View {
    @ObservedObject private var stage = CoupleStage.shared
    private let w: CGFloat = 230, h: CGFloat = 300

    var body: some View {
        VStack(spacing: 8) {
            HStack(spacing: 0) {
                pet(stage.him)
                pet(stage.her)
            }
            .frame(width: 460, height: h)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.74, green: 0.83, blue: 0.95), Color(red: 0.97, green: 0.86, blue: 0.80)],
                                         startPoint: .topLeading, endPoint: .bottomTrailing))
            )
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            Text(stage.caption.isEmpty ? "Click a penguin to poke it." : stage.caption)
                .font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                .frame(width: 460, height: 16)
        }
        .onAppear { stage.appeared() }
        .onDisappear { stage.disappeared() }
    }

    private func pet(_ s: PenguinStage) -> some View {
        PenguinStageView(stage: s)
            .frame(width: w, height: h)
            .contentShape(Rectangle())
            .onTapGesture { s.poke() }
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): s.pointer(at: p, in: CGSize(width: w, height: h))
                case .ended: s.pointer(at: nil, in: .zero)
                }
            }
    }
}
