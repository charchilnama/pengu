import SwiftUI

struct AgentsPage: View {
    @ObservedObject private var store = SessionStore.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { _ in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    PageHeader(title: "Agents", subtitle: "Pengu watches your AI coding agents and asks you here when they need something.")

                    ForEach(ConnectorKind.allCases, id: \.self) { kind in
                        connectorGroup(kind)
                    }

                    PanelGroup {
                        let waiting = store.pendingPermissions.count + store.pendingQuestions.count
                        HStack {
                            Label(waiting > 0 ? "\(waiting) waiting for you" : "Nothing waiting", systemImage: "hand.raised")
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(waiting > 0 ? Color.orange : .primary)
                            Spacer()
                            Button("Open agent card") { AgentCardController.shared.show(reason: .manual) }
                            Button("Release waiting requests") {
                                for r in store.pendingPermissions { store.replyInTerminal(r.id) }
                                for q in store.pendingQuestions { store.replyInTerminal(q.id) }
                                AgentCardController.shared.hide()
                            }
                            .disabled(waiting == 0)
                            .help("Hands every waiting request back to the agent's own prompt in the terminal")
                        }
                    }

                    PanelGroup {
                        Label("Sessions", systemImage: "list.bullet").font(.system(size: 13, weight: .semibold))
                        if store.sessions.isEmpty {
                            Text("No agents running.").foregroundStyle(.secondary)
                        } else {
                            ForEach(store.sessions) { s in
                                HStack {
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(s.project).font(.system(size: 13, weight: .medium))
                                        Text(s.steps.last?.title ?? s.lastPrompt ?? "")
                                            .font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    Spacer()
                                    Text(s.phase.rawValue).font(.system(size: 11)).foregroundStyle(.secondary)
                                    Button("Jump to terminal") { store.jumpToTerminal(sessionId: s.id) }
                                        .controlSize(.small)
                                }
                            }
                        }
                    }
                }
                .padding(22)
            }
        }
    }

    @ViewBuilder private func connectorGroup(_ kind: ConnectorKind) -> some View {
        let c = Connector.make(kind)
        let report = try? c.report()
        PanelGroup {
            Label(c.name, systemImage: "terminal").font(.system(size: 13, weight: .semibold))
            HStack {
                Text(statusText(report?.status)).foregroundStyle(.secondary)
                Spacer()
                Button(report?.status == .connected ? "Review hooks…" : "Connect \(c.name)…") { SetupWindowController.shared.show(kind) }
            }
            if report?.coucouPresent == true {
                Text("Coucou is also connected: approvals may be asked twice. Use one app at a time.")
                    .font(.system(size: 11.5)).foregroundStyle(.orange)
            }
            ForEach(report?.warnings ?? [], id: \.self) { w in
                Text(w).font(.system(size: 11.5)).foregroundStyle(.orange)
            }
            Text("Connecting adds hooks to \((c.path as NSString).abbreviatingWithTildeInPath). You see a preview first, a dated backup is made, and nothing is written until you click Install.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
    }

    private func statusText(_ s: HookInstaller.Status?) -> String {
        switch s {
        case .connected: "Connected: Pengu receives its events."
        case .needsUpdate: "Connected, but the hooks need an update."
        default: "Not connected."
        }
    }
}
