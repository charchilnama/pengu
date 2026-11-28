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
