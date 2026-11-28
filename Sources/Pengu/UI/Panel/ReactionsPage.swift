import SwiftUI
import AppKit

struct ReactionsPage: View {
    @ObservedObject private var feedback = ReactionFeedbackStore.shared
    @ObservedObject private var stage = PenguinStage.shared
    @AppStorage("pengu.reactionOnDesktop") private var alsoOnDesktop = true
    @State private var copied = false

    private static let blurbs: [String: String] = [
        "love": "Happy eyes, dreamy head tilt, two heartbeat pulses.",
        "wink": "A cheeky head tilt, squint and a flipper flick.",
        "stretch": "Rises on its toes, arms up, big yawn, relaxed settle.",
        "tired": "Droopy eyes, nodding head, a long sigh (rate limit).",
        "dance": "Hip sway, alternating feet, head bobbing to a beat.",
        "celebrate": "Crouch, big jump with flippers up, second hop, proud pose.",
        "shiver": "A comedic cold shiver, chattering beak, big shake-off.",
        "surprised": "Startle jump, wide eyes, flippers out, frozen beat.",
        "head-scratch": "A puzzled head scratch with a “hmm”.",
        "waiting": "Impatient weight shifting, looks around, a small sigh.",
        "thinking": "Tilted head, looks up, a little “aha!”.",
        "typing": "Taps with both flippers, eyes reading left to right.",
    ]

    private static let fallBlurbs: [String: String] = [
        "cool": "Pilot chute, canopy opens, sunglasses glint, swings and lands.",
        "plane": "A pilot penguin flies in, hooks a ring on its head and sets it down.",
        "hat": "A propeller hat drops on, whirrs, lowers it, then pops off.",
        "cape": "Crouch, launch, banking flight, hero pose and ta-da.",
    ]

    private static let dragScenes: [(id: String, title: String, blurb: String)] = [
        ("drag.held", "Held", "Hangs by the scruff and swings. Low: surprised with a “!”. High or fast: worried, sweat, wind lines."),
        ("drag.dizzy", "Shake (dizzy)", "Shake it hard (4 quick reversals): spiral eyes and orbiting stars."),
        ("throw.fly", "Throw", "Spins, afterimages, speed lines, comet sparkles, “WHEE!”, bounces, then a dizzy get-up."),
        ("throw.rocket", "Rocket", "A very fast fling: flame, smoke, “ZOOM!”, hard “BONK!” landing."),
        ("throw.wall", "Wall splat", "Squashed flat against the wall (“SPLAT!”), slides down, peels off."),
        ("throw.ceiling", "Ceiling bonk", "Sticks to the ceiling (“BONK!”), stars, then drops."),
    ]

    // Two flexible columns beside the stage (always fits; the cards stack their controls).
    private let columns = [GridItem(.flexible(minimum: 200), spacing: 12, alignment: .top), GridItem(.flexible(minimum: 200), spacing: 12, alignment: .top)]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            // Live stage: watch the reaction here, and play with Pengu.
            VStack(spacing: 10) {
                PenguinStageView(stage: stage)
                    .frame(width: 300, height: 360)
                    .background(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .fill(LinearGradient(colors: [Color(red: 0.74, green: 0.83, blue: 0.95), Color(red: 0.97, green: 0.86, blue: 0.80)],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing))
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(Rectangle())
                    .onTapGesture { stage.poke() }
                    .onContinuousHover { phase in
                        switch phase {
                        case .active(let p): stage.pointer(at: p, in: CGSize(width: 300, height: 360))
                        case .ended: stage.pointer(at: nil, in: .zero)
                        }
                    }
                Text("Click Pengu to poke it. Move your mouse over it and it follows you.")
                    .font(.system(size: 11)).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(width: 300)
                HStack(spacing: 6) {
                    Toggle("Sleep", isOn: $stage.sleeping).toggleStyle(.button)
                    Toggle("Walk", isOn: $stage.walking).toggleStyle(.button)
                    Toggle("Sit", isOn: $stage.sitting).toggleStyle(.button)
                    Button { stage.facingRight.toggle() } label: { Image(systemName: stage.facingRight ? "arrow.right" : "arrow.left") }
                        .help("Walking direction")
                }
                .controlSize(.small)
                Toggle("Also play on the desktop Pengu", isOn: $alsoOnDesktop).font(.system(size: 12)).toggleStyle(.checkbox)
                Spacer(minLength: 0)
            }
            .frame(width: 312)
            .padding(.leading, 22).padding(.top, 22).padding(.trailing, 6)

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        PageHeader(title: "Reactions", subtitle: "Play each one, then mark it Keep, Change or Drop.")
                        Spacer()
                        Button(copied ? "Copied" : "Copy my feedback") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(feedback.summary(), forType: .string)
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { copied = false }
                        }
                        .help("Copies your Keep / Change / Drop notes as text to paste into the chat")
                    }
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(ReactionCatalog.all.enumerated()), id: \.offset) { _, r in
                            ReactionCard(name: r.name, title: r.title, duration: r.duration, blurb: Self.blurbs[r.name] ?? "",
                                         play: { play(r.name) })
                        }
                    }
                    Text("Falls").font(.system(size: 15, weight: .semibold)).padding(.top, 6)
                    Text("What Pengu does when you let go of it high above the floor (random pick). Preview them here.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(FallDirector.all.enumerated()), id: \.offset) { _, f in
                            FallCard(title: f.title, duration: f.duration, blurb: Self.fallBlurbs[f.id] ?? "",
                                     play: { play("fall." + f.id) })
                        }
                    }
                    Text("Drag & throw").font(.system(size: 15, weight: .semibold)).padding(.top, 6)
                    Text("What happens while you hold Pengu and when you let go fast. On the stage the window cannot fly, so the motion is simulated.")
                        .font(.system(size: 12)).foregroundStyle(.secondary)
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Self.dragScenes, id: \.id) { d in
                            FallCard(title: d.title, duration: nil, blurb: d.blurb, play: { stage.play(d.id) })
                        }
                    }
                }
                .padding(22)
            }
        }
    }

    private func play(_ name: String) {
        stage.play(name)
        if alsoOnDesktop { PetController.shared.playReaction(named: name) }
    }
}

private struct ReactionCard: View {
    let name: String
    let title: String
    let duration: Double
    let blurb: String
    let play: () -> Void
    @ObservedObject private var feedback = ReactionFeedbackStore.shared
    @State private var note = ""

    private func tint(_ v: ReactionFeedbackStore.Verdict) -> Color {
        switch v { case .keep: .green; case .change: .orange; case .drop: .red; case .none: .gray }
    }

    var body: some View {
        let entry = feedback.entry(name)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                Text(String(format: "%.1f s", duration)).font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            Text(blurb).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(action: play) {
                Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent).tint(.orange)
            HStack(spacing: 6) {
                ForEach([ReactionFeedbackStore.Verdict.keep, .change, .drop], id: \.self) { v in
                    Button {
                        feedback.set(name, verdict: entry.verdict == v ? ReactionFeedbackStore.Verdict.none : v)
                    } label: {
                        Text(v.rawValue.capitalized).font(.system(size: 11.5, weight: .medium)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .tint(entry.verdict == v ? tint(v) : .gray)
                    .controlSize(.small)
                }
            }
            if let before = feedback.previousText(name), entry.verdict == .none, entry.note.isEmpty {
                Text("Last round: \(before)").font(.system(size: 11)).foregroundStyle(.tertiary).lineLimit(2)
            }
            TextField("Note (what to change?)", text: $note)
                .textFieldStyle(.roundedBorder).font(.system(size: 12))
                .onSubmit { feedback.set(name, note: note) }
                .onChange(of: note) { _, v in feedback.set(name, note: v) }
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
        .onAppear { note = entry.note }
    }
}

private struct FallCard: View {
    let title: String
    let duration: Double?
    let blurb: String
    let play: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title).font(.system(size: 14, weight: .semibold))
                Spacer()
                if let duration { Text(String(format: "%.1f s", duration)).font(.system(size: 11)).foregroundStyle(.tertiary) }
            }
            Text(blurb).font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Button(action: play) { Label("Play", systemImage: "play.fill").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).tint(.orange)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
