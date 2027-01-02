import SwiftUI

struct HomePage: View {
    @ObservedObject var nav: PanelNavigation
    @ObservedObject private var store = SessionStore.shared

    var body: some View {
        // Re-read the pet's state twice a second (the pet is not an observable object).
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let pet = PetController.shared
            let report = try? HookInstaller.standard().report()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Pengu", subtitle: "Your desktop penguin and AI agent watcher")

                    PanelGroup {
                        Label("Pet", systemImage: "pawprint").font(.system(size: 13, weight: .semibold))
                        HStack {
                            Text(pet.isVisible ? (pet.isSleeping ? "Asleep" : "Awake") : "Hidden")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Button(pet.isVisible ? "Hide Pengu" : "Show Pengu") { pet.setVisible(!pet.isVisible) }
                            Button(pet.isSleeping ? "Wake up" : "Put to sleep") {
                                if pet.isSleeping { pet.wakeUp() } else { pet.sleepNow() }
                            }
                            .disabled(!pet.isVisible)
                        }
                    }

                    PanelGroup {
                        Label("AI agents", systemImage: "sparkles").font(.system(size: 13, weight: .semibold))
                        HStack(spacing: 6) {
                            Circle().fill(color(for: report?.status)).frame(width: 8, height: 8)
                            Text(statusText(report?.status)).foregroundStyle(.secondary)
                            Spacer()
                            Button(report?.status == .connected ? "Review hooks…" : "Connect Claude Code…") { SetupWindowController.shared.show() }
                        }
                        let waiting = store.pendingPermissions.count + store.pendingQuestions.count
                        HStack {
                            Text(waiting > 0 ? "\(waiting) request\(waiting == 1 ? "" : "s") waiting for you" : "Nothing waiting")
                                .foregroundStyle(waiting > 0 ? Color.orange : .secondary)
                            Text("· \(store.sessions.count) session\(store.sessions.count == 1 ? "" : "s")").foregroundStyle(.secondary)
                            Spacer()
                            Button("Open agent card") { AgentCardController.shared.show(reason: .manual) }
                        }
                        if report?.coucouPresent == true {
                            Text("Coucou is also connected: approvals may be asked twice. Use one app at a time.")
                                .font(.system(size: 11.5)).foregroundStyle(.orange)
                        }
                    }

                    PanelGroup {
                        Label("Reactions", systemImage: "face.smiling").font(.system(size: 13, weight: .semibold))
                        HStack {
                            Text("\(ReactionCatalog.all.count) reactions to preview and rate").foregroundStyle(.secondary)
                            Spacer()
                            Button("Open Reactions") { nav.page = .reactions }
                        }
                    }

                    CoupleHomeCard(pet: pet)
                }
                .padding(22)
            }
        }
    }

    private func color(for s: HookInstaller.Status?) -> Color {
        switch s { case .connected: .green; case .needsUpdate: .orange; default: .gray }
    }
    private func statusText(_ s: HookInstaller.Status?) -> String {
        switch s {
        case .connected: "Claude Code is connected"
        case .needsUpdate: "Claude Code hooks need an update"
        default: "Claude Code is not connected"
        }
    }
}


// MARK: Reusable couple widgets (move to CoupleWidgets.swift when xcodegen is rerun)

/// Display name of a pet: him / her names in a couple, else "Pengu".
@MainActor func panelPetName(_ p: PetController) -> String {
    switch p.coupleRole {
    case .him?: return CoupleNames.him()
    case .her?: return CoupleNames.her()
    case nil: return "Pengu"
    }
}

@MainActor func panelPetState(_ p: PetController) -> String {
    p.isVisible ? (p.isSleeping ? "Asleep" : "Awake") : "Hidden"
}

/// One chip per penguin: name, screen, state.
struct PetStatusChip: View {
    let name: String
    let screen: String?
    let state: String
    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(state == "Awake" ? Color.green : (state == "Asleep" ? Color.indigo : Color.gray)).frame(width: 7, height: 7)
            Text(name).font(.system(size: 12, weight: .semibold))
            if let screen { Text(screen).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1) }
            Text(state).font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .padding(.horizontal, 10).padding(.vertical, 5)
        .background(Capsule().fill(Color.primary.opacity(0.07)))
    }
}

/// A labelled 0...1 bar with a value word on the right.
struct MoodBar: View {
    let title: String
    let value: Double
    let word: String
    var tint: Color = .accentColor
    var body: some View {
        HStack(spacing: 8) {
            Text(title).font(.system(size: 12)).frame(width: 64, alignment: .leading)
            ProgressView(value: min(1, max(0, value))).tint(tint)
            Text(word).font(.system(size: 11.5)).foregroundStyle(.secondary).frame(width: 56, alignment: .trailing)
        }
    }
}

/// Home dashboard card for couple mode.
struct CoupleHomeCard: View {
    let pet: PetController

    var body: some View {
        let pets = pet.panelPets
        PanelGroup {
            Label("Couple", systemImage: "heart").font(.system(size: 13, weight: .semibold))
            if pet.isCoupled, pets.count >= 2 {
                let dir = CoupleDirector.shared
                HStack(spacing: 10) {
                    ForEach(Array(pets.prefix(2).enumerated()), id: \.offset) { _, p in miniCard(p) }
                }
                let anger = dir.mood.anger, affinity = dir.mood.affinity
                MoodBar(title: "Mood", value: anger, word: anger < 0.25 ? "calm" : (anger < 0.6 ? "grumpy" : "angry"),
                        tint: anger < 0.25 ? .green : (anger < 0.6 ? .orange : .red))
                MoodBar(title: "Affinity", value: affinity, word: "\(Int(affinity * 100))%", tint: .pink)
                let secs = dir.secondsToNextVisit
                HStack {
                    Text(dir.isBusy ? "Visiting now" : "Next visit in \(Self.format(secs))").foregroundStyle(.secondary)
                    Spacer()
                    Button("Call partner now") { _ = pet.callPartner() }.disabled(dir.isBusy)
                }
                if let id = dir.lastScenePlayed, let ep = CoupleEpisodes.named(id) {
                    Text("Last scene: \(ep.title)").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                }
            } else {
                Text(pet.coupleEnabled
                     ? "Connect a second screen, or turn on both penguins for one screen in the Couple settings."
                     : "Couple mode is off. Turn it on in the Couple settings.")
                    .font(.system(size: 12)).foregroundStyle(.secondary)
            }
        }
    }

    private func miniCard(_ p: PetController) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(panelPetName(p)).font(.system(size: 13, weight: .semibold))
            Text("\(panelPetState(p)) · \(p.panelScreenName)").font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
            Button(p.isSleeping ? "Wake" : "Sleep") { if p.isSleeping { p.wakeUp() } else { p.sleepNow() } }
                .disabled(!p.isVisible)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    static func format(_ s: Double) -> String {
        let t = Int(s.rounded(.up))
        return t >= 60 ? "\(t / 60) min \(t % 60) s" : "\(t) s"
    }
}
