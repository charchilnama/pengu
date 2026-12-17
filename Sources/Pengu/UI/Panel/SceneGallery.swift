import SwiftUI

/// Filter chips of the scene gallery. Reaction scenes are shown under Fun.
enum SceneFamily: String, CaseIterable, Identifiable {
    case all, greeting, fun, tease, fight, makeUp, cozy
    var id: String { rawValue }
    var title: String {
        switch self {
        case .all: "All"
        case .greeting: "Greeting"
        case .fun: "Fun"
        case .tease: "Tease"
        case .fight: "Fight"
        case .makeUp: "Make-up"
        case .cozy: "Cosy"
        }
    }
    var color: Color {
        switch self {
        case .all: .gray
        case .greeting: .blue
        case .fun: .orange
        case .tease: .purple
        case .fight: .red
        case .makeUp: .pink
        case .cozy: .green
        }
    }
    static func of(_ kind: CoupleSceneKind) -> SceneFamily {
        switch kind {
        case .greeting: .greeting
        case .fun, .reaction: .fun
        case .tease: .tease
        case .fight: .fight
        case .makeUp: .makeUp
        case .cozy: .cozy
        }
    }
}

/// Pure helpers for the gallery (no UI state).
enum SceneGalleryLogic {
    /// Rough scene length in seconds: play, wait, sit, chase and follow steps (walks are not counted).
    static func length(_ steps: [CoupleStepKind]) -> Double {
        steps.reduce(0) { sum, s in
            switch s {
            case .play(_, let sec), .wait(let sec), .sit(let sec): sum + sec
            case .chase(_, let sec), .follow(_, let sec): sum + sec
            default: sum
            }
        }
    }
    /// Scenes of one family (or all) whose id or title contains the query (case-insensitive).
    static func filter(_ all: [CoupleEpisode], family: SceneFamily, query: String) -> [CoupleEpisode] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        return all.filter { ep in
            (family == .all || SceneFamily.of(ep.kind) == family)
                && (q.isEmpty || ep.id.lowercased().contains(q) || ep.title.lowercased().contains(q))
        }
    }
    /// Greetings are always on and have no switch.
    static func switchable(_ eps: [CoupleEpisode]) -> [CoupleEpisode] { eps.filter { $0.kind != .greeting } }
}

/// Search, family chips, bulk switches and the grid of scene cards.
struct SceneGallery: View {
    @State private var query = ""
    @State private var family: SceneFamily = .all
    @State private var tick = 0   // bumps to refresh after toggling (settings live in UserDefaults)
    @ObservedObject private var stage = CoupleStage.shared

    private let all = CoupleEpisodes.all

    var body: some View {
        let shown = SceneGalleryLogic.filter(all, family: family, query: query)
        let switchable = SceneGalleryLogic.switchable(all)
        let off = CoupleSceneSettings.disabled()
        let onCount = switchable.filter { !off.contains($0.id) }.count + (all.count - switchable.count)
        let hammerCount = all.filter(\.usesHammer).count
        let _ = tick
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Scene gallery", systemImage: "square.grid.2x2").font(.system(size: 13, weight: .semibold))
                Spacer()
                Label("\(hammerCount) hammer scenes", systemImage: "hammer")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Text("\(onCount) of \(all.count) on").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
            }
            TextField("Search scenes by id or title", text: $query).textFieldStyle(.roundedBorder)
            HStack(spacing: 6) {
                ForEach(SceneFamily.allCases) { f in
                    Button { family = f } label: {
                        HStack(spacing: 4) {
                            if f != .all { Circle().fill(f.color).frame(width: 7, height: 7) }
                            Text(f.title)
                        }
                        .font(.system(size: 11.5, weight: family == f ? .semibold : .regular))
                        .padding(.horizontal, 9).padding(.vertical, 4)
                        .background(Capsule().fill(family == f ? Color.accentColor.opacity(0.25) : Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            HStack {
                Text("\(shown.count) shown").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                Spacer()
                Button("Enable all shown") { setShown(shown, true) }
                Button("Disable all shown") { setShown(shown, false) }
            }
            .controlSize(.small)
            if shown.isEmpty {
                Text("No scenes match.").font(.system(size: 12)).foregroundStyle(.secondary).padding(.vertical, 20)
            } else {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 10, alignment: .top)], spacing: 10) {
                    ForEach(shown, id: \.id) { ep in
                        SceneCard(episode: ep, previewing: stage.isPlaying, onChange: { tick += 1 })
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    private func setShown(_ eps: [CoupleEpisode], _ on: Bool) {
        CoupleSceneSettings.setAll(enabled: on, ids: SceneGalleryLogic.switchable(eps).map(\.id))
        tick += 1
    }
}

struct SceneCard: View {
    let episode: CoupleEpisode
    let previewing: Bool
    var onChange: () -> Void

    var body: some View {
        let fam = SceneFamily.of(episode.kind)
        let isGreeting = episode.kind == .greeting
        let pet = PetController.shared
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Circle().fill(fam.color).frame(width: 8, height: 8)
                Text(episode.id).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(.secondary)
                Spacer()
                if episode.usesHammer { Image(systemName: "hammer").font(.system(size: 11)).foregroundStyle(.orange) }
                Text("\(Int(SceneGalleryLogic.length(episode.steps).rounded()))s")
                    .font(.system(size: 11)).foregroundStyle(.tertiary)
            }
            Text(episode.title).font(.system(size: 12.5, weight: .medium)).lineLimit(2)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) {
                Button("Preview") { CoupleStage.shared.preview(episodeID: episode.id) }
                Button("Play on desktop") { pet.playScene(episode.id) }.disabled(!pet.isCoupled)
                Spacer(minLength: 0)
                if isGreeting {
                    Text("always on").font(.system(size: 10.5)).foregroundStyle(.tertiary)
                } else {
                    Toggle("", isOn: Binding(
                        get: { CoupleSceneSettings.isEnabled(episode.id) },
                        set: { CoupleSceneSettings.setEnabled(episode.id, $0); onChange() }))
                        .toggleStyle(.switch).labelsHidden().controlSize(.mini)
                }
            }
            .controlSize(.small)
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
