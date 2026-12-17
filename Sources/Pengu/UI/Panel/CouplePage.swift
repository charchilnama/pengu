import SwiftUI

/// Couple page: status, settings, live preview and the scene gallery.
struct CouplePage: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                PageHeader(title: "Couple", subtitle: "A he-penguin and a she-penguin who visit each other across your screens.")
                CoupleStatusCard()
                CoupleSection()
                CoupleLivePreview()
                SceneGallery()
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Live two-penguin preview with its caption.
struct CoupleLivePreview: View {
    @ObservedObject private var stage = CoupleStage.shared
    var body: some View {
        PanelGroup {
            HStack {
                Label("Live preview", systemImage: "play.rectangle").font(.system(size: 13, weight: .semibold))
                Spacer()
                if stage.isPlaying { Button("Stop") { stage.stop() }.controlSize(.small) }
            }
            CoupleStagePanel()
            Text(stage.caption.isEmpty ? "Press Preview on a scene below." : stage.caption)
                .font(.system(size: 12)).foregroundStyle(.secondary)
        }
    }
}

/// Names, mood, affinity, next visit, last scene and the quick buttons.
struct CoupleStatusCard: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            let pet = PetController.shared
            let dir = CoupleDirector.shared
            let mood = dir.mood
            PanelGroup {
                HStack {
                    Label("Status", systemImage: "heart.text.square").font(.system(size: 13, weight: .semibold))
                    Spacer()
                    Toggle("Couple mode", isOn: Binding(get: { pet.coupleEnabled }, set: { pet.coupleEnabled = $0 }))
                        .toggleStyle(.switch).controlSize(.small)
                }
                HStack(spacing: 14) {
                    nameBadge(CoupleNames.him(), "Him", .blue)
                    nameBadge(CoupleNames.her(), "Her", .pink)
                    Spacer()
                }
                meter("Her mood", Self.moodWord(mood.anger), mood.anger, gradient: [.green, .yellow, .red])
                meter("Affinity", Self.affinityWord(mood.affinity), mood.affinity, gradient: [.gray, .pink])
                Text(Self.visitText(coupled: pet.isCoupled, seconds: dir.secondsToNextVisit))
                    .font(.system(size: 12.5))
                Text("Last scene: " + (dir.lastScenePlayed.flatMap { CoupleEpisodes.named($0) }.map { "\($0.id)  \($0.title)" } ?? "none yet"))
                    .font(.system(size: 12)).foregroundStyle(.secondary)
                HStack {
                    Button("Call partner now") { pet.callPartner() }
                    Button("Swap he / she") { pet.coupleSwapped.toggle() }
                    Spacer()
                }
                .disabled(!pet.isCoupled)
            }
        }
    }

    private func nameBadge(_ name: String, _ badge: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Text(name).font(.system(size: 13, weight: .medium))
            Text(badge).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).padding(.vertical, 2)
                .background(Capsule().fill(color.opacity(0.25)))
        }
    }

    private func meter(_ title: String, _ word: String, _ value: Double, gradient: [Color]) -> some View {
        HStack(spacing: 10) {
            Text(title).font(.system(size: 12)).frame(width: 70, alignment: .leading)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(LinearGradient(colors: gradient, startPoint: .leading, endPoint: .trailing))
                        .frame(width: max(6, g.size.width * min(1, max(0, value))))
                }
            }
            .frame(height: 8)
            Text(word).font(.system(size: 12)).foregroundStyle(.secondary).frame(width: 70, alignment: .leading)
        }
    }

    static func moodWord(_ a: Double) -> String {
        switch a { case ..<0.2: "calm"; case ..<0.5: "annoyed"; case ..<0.8: "angry"; default: "furious" }
    }
    static func affinityWord(_ a: Double) -> String {
        switch a { case ..<0.25: "distant"; case ..<0.5: "friendly"; case ..<0.8: "close"; default: "in love" }
    }
    static func visitText(coupled: Bool, seconds: Double) -> String {
        guard coupled else { return "Not paired (needs two screens, \"A penguin on every screen\" and couple mode on)" }
        guard seconds > 0 else { return "Visiting now" }
        let s = Int(seconds.rounded(.up))
        return s >= 60 ? "Next visit in \(s / 60)m \(s % 60)s" : "Next visit in \(s)s"
    }
}
