import SwiftUI

// SwiftUI content of the agent card. Native look (material, system fonts, SF Symbols) with the
// Pengu palette as accents. Logic reused from Coucou's views (MIT): approval, question, finished, diff.

// MARK: - Palette

enum CardTheme {
    static let charcoal = Color(red: 0x2D / 255, green: 0x2D / 255, blue: 0x34 / 255)
    static let ivory = Color(red: 0xF8 / 255, green: 0xF8 / 255, blue: 0xF8 / 255)
    static let orange = Color(red: 0xFF / 255, green: 0xA7 / 255, blue: 0x26 / 255)
    static let green = Color(red: 0.30, green: 0.72, blue: 0.45)
    static let red = Color(red: 0.90, green: 0.33, blue: 0.30)
    static let blue = Color(red: 0.36, green: 0.58, blue: 0.95)

    static let width: CGFloat = 380
    static let maxHeight: CGFloat = 460
    static let corner: CGFloat = 18
    static let tailHeight: CGFloat = 10
}

// MARK: - Model

@MainActor
final class AgentCardModel: ObservableObject {
    enum Nav: Equatable {
        case overview
        case detail(String)
        case diff(String, UUID)
    }
    @Published var nav: Nav = .overview
    @Published var pinned = false
    /// True while the card should show a waiting request (permission / question) instead of the overview.
    /// Set when a request arrives or when the user taps a session that has one; cleared when the card is opened by hand.
    @Published var pendingFocus = false
    /// Which session's request to show first (nil = the oldest waiting request).
    @Published var focusSessionId: String?
    /// Set while a just-finished session is shown for a few seconds.
    @Published var finishedSessionId: String?
    /// Tail tip x, from the card's leading edge.
    @Published var tailX: CGFloat = CardTheme.width / 2
    /// Measured size of the bubble including the tail.
    @Published var bubbleSize: CGSize = .zero
    /// Most height the whole card may take (screen's visible height minus margins); scroll areas shrink to fit.
    @Published var heightCap: CGFloat = 10_000
    /// Esc: collapse the card without deciding anything.
    var onCollapse: () -> Void = {}
}

// MARK: - Bubble shape (rounded card with a tail pointing down at the pet)

struct CardBubble: Shape {
    var tailX: CGFloat
    var animatableData: CGFloat {
        get { tailX }
        set { tailX = newValue }
    }

    func path(in r: CGRect) -> Path {
        let R = CardTheme.corner
        let th = CardTheme.tailHeight
        let bottom = r.maxY - th
        let tx = min(max(tailX, R + 14), r.width - R - 14)
        var p = Path()
        p.move(to: CGPoint(x: r.minX + R, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX - R, y: r.minY))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: r.minY), tangent2End: CGPoint(x: r.maxX, y: r.minY + R), radius: R)
        p.addLine(to: CGPoint(x: r.maxX, y: bottom - R))
        p.addArc(tangent1End: CGPoint(x: r.maxX, y: bottom), tangent2End: CGPoint(x: r.maxX - R, y: bottom), radius: R)
        p.addLine(to: CGPoint(x: r.minX + tx + 11, y: bottom))
        p.addQuadCurve(to: CGPoint(x: r.minX + tx, y: r.maxY), control: CGPoint(x: r.minX + tx + 3, y: bottom + 1))
        p.addQuadCurve(to: CGPoint(x: r.minX + tx - 11, y: bottom), control: CGPoint(x: r.minX + tx - 3, y: bottom + 1))
        p.addLine(to: CGPoint(x: r.minX + R, y: bottom))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: bottom), tangent2End: CGPoint(x: r.minX, y: bottom - R), radius: R)
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + R))
        p.addArc(tangent1End: CGPoint(x: r.minX, y: r.minY), tangent2End: CGPoint(x: r.minX + R, y: r.minY), radius: R)
        p.closeSubpath()
        return p
    }
}

private struct SizeKey: PreferenceKey {
    static let defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) { value = nextValue() }
}

/// Vertical scroll that is only as tall as its content, up to `maxHeight`.
struct CardHeightCapKey: EnvironmentKey { static let defaultValue: CGFloat = 10_000 }
extension EnvironmentValues {
    var cardHeightCap: CGFloat {
        get { self[CardHeightCapKey.self] }
        set { self[CardHeightCapKey.self] = newValue }
    }
}

struct FittedScroll<Content: View>: View {
    let maxHeight: CGFloat
    @ViewBuilder var content: Content
    @State private var h: CGFloat = 0
    @Environment(\.cardHeightCap) private var cap
    /// Header, buttons, padding and tail around a scroll area (so the buttons always stay on screen).
    private static var chrome: CGFloat { 170 }

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            content.onGeometryChange(for: CGFloat.self) { $0.size.height } action: { h = $0 }
        }
        .frame(height: min(h > 0 ? min(h, maxHeight) : maxHeight, max(90, cap - Self.chrome)))
    }
}

// MARK: - Root

struct AgentCardRoot: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: AgentCardModel

    private enum Route {
        case permission(PermissionRequest)
        case question(QuestionRequest)
        case finished(AgentSession)
        case overview, detail(AgentSession), diff(AgentSession, AgentStep)
    }

    private func earliestPending(for sessionId: String?) -> Route? {
        let perms = store.pendingPermissions.filter { sessionId == nil || $0.sessionId == sessionId }
        let qs = store.pendingQuestions.filter { sessionId == nil || $0.sessionId == sessionId }
        switch (perms.first, qs.first) {
        case let (p?, q?): return p.receivedAt <= q.receivedAt ? .permission(p) : .question(q)
        case let (p?, nil): return .permission(p)
        case let (nil, q?): return .question(q)
        case (nil, nil): return nil
        }
    }

    private var route: Route {
        // Oldest waiting request first (arrival order). A newer request never takes over the card while the user is
        // answering an older one: it waits in the queue ("+N more") until the current one is answered.
        // The overview (Agents window) is shown when the card was opened by hand; tapping a session that is waiting
        // on the user brings its request back (`pendingFocus`).
        if model.pendingFocus, let r = earliestPending(for: model.focusSessionId) ?? earliestPending(for: nil) { return r }
        if let id = model.finishedSessionId, let s = store.sessions.first(where: { $0.id == id }) { return .finished(s) }
        switch model.nav {
        case .overview: return .overview
        case .detail(let id):
            if let s = store.sessions.first(where: { $0.id == id }) { return .detail(s) }
            return .overview
        case .diff(let id, let stepId):
            if let s = store.sessions.first(where: { $0.id == id }), let st = s.steps.first(where: { $0.id == stepId }) {
                return .diff(s, st)
            }
            return .overview
        }
    }

    var body: some View {
        content
            .frame(width: CardTheme.width)
            .padding(.bottom, CardTheme.tailHeight)
            .background(
                CardBubble(tailX: model.tailX)
                    .fill(.regularMaterial)
                    .overlay(CardBubble(tailX: model.tailX).fill(CardTheme.charcoal.opacity(0.06)))
                    .overlay(CardBubble(tailX: model.tailX).stroke(Color.primary.opacity(0.10), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.22), radius: 14, y: 5)
                    .allowsHitTesting(false)
            )
            // Size of the card (what the controller places on screen). onGeometryChange fires reliably in a
            // hosted panel; the old GeometryReader + PreferenceKey stayed at (0, 0), so the card was never placed.
            .onGeometryChange(for: CGSize.self) { $0.size } action: { s in
                if s != model.bubbleSize { model.bubbleSize = s }
            }
            // Small grip at the top edge: "drag me" (any part of the card can be dragged, see AgentCardPanel).
            .overlay(alignment: .top) {
                Capsule().fill(Color.primary.opacity(0.22)).frame(width: 34, height: 4).padding(.top, 5).allowsHitTesting(false)
            }
            .environment(\.cardHeightCap, model.heightCap)
            .onExitCommand { model.onCollapse() }
            .animation(.snappy(duration: 0.22), value: model.nav)
    }

    @ViewBuilder private var content: some View {
        switch route {
        case .permission(let r):
            PermissionCard(store: store, request: r, session: store.sessions.first { $0.id == r.sessionId })
                .id(r.id)
        case .question(let q):
            QuestionCard(store: store, request: q, session: store.sessions.first { $0.id == q.sessionId })
                .id(q.id)   // fresh selections for every request
        case .finished(let s):
            FinishedCard(store: store, model: model, session: s)
        case .overview:
            OverviewCard(store: store, model: model)
        case .detail(let s):
            DetailCard(store: store, model: model, session: s)
        case .diff(let s, let st):
            DiffCard(model: model, session: s, step: st)
        }
    }
}

// MARK: - Shared bits

func agentName(_ k: AgentKind) -> String {
    switch k {
    case .claude: "Claude Code"
    case .codex: "Codex"
    case .antigravity: "Antigravity"
    case .gemini: "Gemini"
    case .other: "Agent"
    }
}

private func phaseInfo(_ p: SessionPhase) -> (String, Color) {
    switch p {
    case .idle: ("Idle", .secondary)
    case .working: ("Working", CardTheme.blue)
    case .thinking: ("Thinking", CardTheme.blue)
    case .waitingPermission: ("Needs approval", CardTheme.orange)
    case .waitingAnswer: ("Has a question", CardTheme.orange)
    case .finished: ("Finished", CardTheme.green)
    case .error: ("Error", CardTheme.red)
    }
}

func stepSymbol(_ k: AgentStep.Kind) -> String {
    switch k {
    case .read: "doc.text"
    case .edit: "pencil"
    case .write: "square.and.pencil"
    case .run: "terminal"
    case .search: "magnifyingglass"
    case .web: "globe"
    case .task: "person.2"
    case .other: "circle.dashed"
    }
}

struct PhaseChip: View {
    let phase: SessionPhase
    var body: some View {
        let (text, color) = phaseInfo(phase)
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text).font(.system(size: 10.5, weight: .semibold))
        }
        .foregroundStyle(color)
        .padding(.horizontal, 7).padding(.vertical, 3)
        .background(Capsule().fill(color.opacity(0.14)))
    }
}

private func relative(_ d: Date) -> String {
    let s = Int(Date().timeIntervalSince(d))
    if s < 5 { return "now" }
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    if s < 86_400 { return "\(s / 3600)h" }
    return "\(s / 86_400)d"
}

struct CardButton: View {
    enum Style { case primary, secondary, destructive }
    let title: String
    var icon: String?
    var style: Style = .secondary
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .semibold)) }
                Text(title).font(.system(size: 13, weight: .semibold))
            }
            .frame(maxWidth: .infinity, minHeight: 30)
            .foregroundStyle(fg)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(bg))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.primary.opacity(style == .secondary ? 0.12 : 0), lineWidth: 0.5))
            .contentShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
        }
        .buttonStyle(.plain)
    }
    private var fg: Color {
        switch style {
        case .primary: CardTheme.charcoal
        case .secondary: .primary
        case .destructive: CardTheme.red
        }
    }
    private var bg: Color {
        switch style {
        case .primary: CardTheme.orange
        case .secondary: Color.primary.opacity(0.07)
        case .destructive: CardTheme.red.opacity(0.12)
        }
    }
}

struct LinkButton: View {
    let title: String
    var icon: String?
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let icon { Image(systemName: icon).font(.system(size: 10.5)) }
                Text(title).font(.system(size: 12))
            }
            .foregroundStyle(.secondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

private struct CardHeader: View {
    let title: String
    var subtitle: String?
    var symbol: String
    var tint: Color = CardTheme.orange
    var trailing: AnyView?

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(Circle().fill(tint.opacity(0.16)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                if let subtitle {
                    Text(subtitle).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
    }
}

struct CodeBox: View {
    let text: String
    var maxHeight: CGFloat = 130
    var body: some View {
        FittedScroll(maxHeight: maxHeight) {
            Text(text)
                .font(.system(size: 11.5, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
        }
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CardTheme.charcoal.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
    }
}

// MARK: - Overview

struct OverviewCard: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: AgentCardModel

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            CardHeader(
                title: store.sessions.isEmpty ? "Pengu" : "Agents",
                subtitle: store.sessions.isEmpty ? nil : "\(store.sessions.count) session\(store.sessions.count == 1 ? "" : "s")",
                symbol: "bird.fill",
                trailing: AnyView(PinButton(model: model))
            )
            let waiting = store.pendingPermissions.count + store.pendingQuestions.count
            if waiting > 0 {
                // A response that was closed or collapsed is never lost: it waits here until answered.
                Button {
                    model.focusSessionId = nil
                    model.pendingFocus = true
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "hand.raised.fill").font(.system(size: 12))
                        Text(waiting == 1 ? "1 request is waiting for you" : "\(waiting) requests are waiting for you")
                            .font(.system(size: 12, weight: .semibold))
                        Spacer(minLength: 4)
                        Text("Answer").font(.system(size: 12, weight: .semibold))
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 11).padding(.vertical, 8)
                    .foregroundStyle(CardTheme.charcoal)
                    .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CardTheme.orange))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if store.sessions.isEmpty {
                EmptyAgents()
            } else {
                FittedScroll(maxHeight: CardTheme.maxHeight - 90) {
                    VStack(spacing: 6) {
                        ForEach(store.sessions) { s in
                            SessionRow(session: s) {
                                if store.pendingPermissions.contains(where: { $0.sessionId == s.id })
                                    || store.pendingQuestions.contains(where: { $0.sessionId == s.id }) {
                                    // This agent is waiting on you: bring its request back.
                                    model.focusSessionId = s.id
                                    model.pendingFocus = true
                                } else {
                                    model.nav = .detail(s.id)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(14)
    }
}

struct PinButton: View {
    @ObservedObject var model: AgentCardModel
    var body: some View {
        Button { model.pinned.toggle() } label: {
            Image(systemName: model.pinned ? "pin.fill" : "pin")
                .font(.system(size: 11))
                .foregroundStyle(model.pinned ? CardTheme.orange : .secondary)
                .rotationEffect(.degrees(model.pinned ? 0 : 45))
                .frame(width: 24, height: 24)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(model.pinned ? "Unpin (click outside closes the card)" : "Pin the card open")
    }
}

struct EmptyAgents: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "moon.zzz")
                .font(.system(size: 26, weight: .light))
                .foregroundStyle(.secondary)
            Text("No agents running").font(.system(size: 13.5, weight: .semibold))
            Text("Connect Claude Code from the menu bar")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 18)
    }
}

struct SessionRow: View {
    let session: AgentSession
    let tap: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: tap) {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(session.project).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                    Text(agentName(session.agent)).font(.system(size: 11)).foregroundStyle(.secondary)
                    Spacer(minLength: 4)
                    PhaseChip(phase: session.phase)
                }
                HStack(spacing: 6) {
                    if let last = session.steps.last {
                        Image(systemName: stepSymbol(last.kind)).font(.system(size: 10)).foregroundStyle(.secondary)
                        Text(last.title).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    } else if let p = session.lastPrompt {
                        Text(p).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(1)
                    } else {
                        Text("No activity yet").font(.system(size: 11.5)).foregroundStyle(.tertiary)
                    }
                    Spacer(minLength: 4)
                    Text(relative(session.updatedAt)).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 11).padding(.vertical, 9)
            .background(RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.primary.opacity(hover ? 0.10 : 0.06)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Session detail

struct DetailCard: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: AgentCardModel
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { model.nav = .overview } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 1) {
                    Text(session.project).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(agentName(session.agent)).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                PhaseChip(phase: session.phase)
            }
            if let p = session.lastPrompt, !p.isEmpty {
                Text(p).font(.system(size: 11.5)).foregroundStyle(.secondary).lineLimit(2)
                    .padding(8).frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.primary.opacity(0.06)))
            }
            if session.phase == .finished, let msg = session.finalMessage, !msg.isEmpty {
                MarkdownLite(text: msg, maxLines: 6)
            }
            let steps = Array(session.steps.suffix(40).reversed())
            if steps.isEmpty {
                Text("No steps yet").font(.system(size: 12)).foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity).padding(.vertical, 12)
            } else {
                FittedScroll(maxHeight: 250) {
                    VStack(spacing: 2) {
                        ForEach(steps) { st in
                            StepRow(step: st) {
                                if st.diff != nil { model.nav = .diff(session.id, st.id) }
                            }
                        }
                    }
                }
            }
            HStack {
                LinkButton(title: "Open terminal", icon: "arrow.up.forward.app") { store.jumpToTerminal(sessionId: session.id) }
                Spacer()
            }
        }
        .padding(14)
    }
}

struct StepRow: View {
    let step: AgentStep
    let tap: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: tap) {
            HStack(spacing: 8) {
                Image(systemName: stepSymbol(step.kind))
                    .font(.system(size: 10.5))
                    .foregroundStyle(step.diff != nil ? CardTheme.orange : .secondary)
                    .frame(width: 18)
                Text(step.title).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 6)
                if step.diff != nil {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .semibold)).foregroundStyle(.tertiary)
                } else {
                    Text(relative(step.date)).font(.system(size: 10.5)).foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 6).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(hover && step.diff != nil ? 0.08 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Diff

struct DiffBody: View {
    let diff: FileDiff
    var maxHeight: CGFloat = 300

    var body: some View {
        if diff.tooLarge || diff.hunks.isEmpty {
            Text(diff.tooLarge ? "Diff too large to show  +\(diff.added) -\(diff.removed)" : "No changes")
                .font(.system(size: 11.5)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 14)
        } else {
            FittedScroll(maxHeight: maxHeight) {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(diff.hunks.enumerated()), id: \.offset) { i, h in
                        if i > 0 {
                            Text("···").font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity).padding(.vertical, 2)
                        }
                        ForEach(Array(h.lines.enumerated()), id: \.offset) { _, l in DiffLineView(line: l) }
                    }
                }
            }
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(CardTheme.charcoal.opacity(0.10)))
            .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).stroke(Color.primary.opacity(0.08), lineWidth: 0.5))
        }
    }
}

struct DiffLineView: View {
    let line: DiffLine
    var body: some View {
        let (sign, color): (String, Color) = switch line.kind {
        case .added: ("+", CardTheme.green)
        case .removed: ("-", CardTheme.red)
        case .context: (" ", .clear)
        }
        HStack(alignment: .top, spacing: 0) {
            Text(line.kind == .removed ? "\(line.origLine)" : (line.newLine > 0 ? "\(line.newLine)" : ""))
                .font(.system(size: 10, design: .monospaced)).foregroundStyle(.tertiary)
                .frame(width: 30, alignment: .trailing).padding(.trailing, 4)
            Text(sign).font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(color == .clear ? Color.secondary : color).frame(width: 12)
            Text(line.text.isEmpty ? " " : line.text)
                .font(.system(size: 11, design: .monospaced))
                .lineLimit(1).truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1.5)
        .background(color.opacity(color == .clear ? 0 : 0.16))
    }
}

struct DiffCard: View {
    @ObservedObject var model: AgentCardModel
    let session: AgentSession
    let step: AgentStep

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Button { model.nav = .detail(session.id) } label: {
                    Image(systemName: "chevron.left").font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 1) {
                    Text(step.diff?.name ?? step.title).font(.system(size: 13.5, weight: .semibold)).lineLimit(1)
                    Text(session.project).font(.system(size: 11.5)).foregroundStyle(.secondary)
                }
                Spacer()
                if let d = step.diff { DiffCounts(added: d.added, removed: d.removed) }
            }
            if let d = step.diff { DiffBody(diff: d, maxHeight: CardTheme.maxHeight - 90) }
        }
        .padding(14)
    }
}

struct DiffCounts: View {
    let added: Int
    let removed: Int
    var body: some View {
        HStack(spacing: 5) {
            Text("+\(added)").foregroundStyle(CardTheme.green)
            Text("-\(removed)").foregroundStyle(CardTheme.red)
        }
        .font(.system(size: 11.5, weight: .semibold, design: .monospaced))
    }
}

// MARK: - Permission

struct PermissionCard: View {
    @ObservedObject var store: SessionStore
    let request: PermissionRequest
    let session: AgentSession?

    private var verb: String {
        switch request.tool {
        case "Bash": "run a command"
        case "Edit", "MultiEdit", "NotebookEdit": "edit a file"
        case "Write": "write a file"
        case "WebFetch", "WebSearch": "use the web"
        default: "use \(request.tool)"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            CardHeader(
                title: "\(agentName(session?.agent ?? .claude)) wants to \(verb)",
                subtitle: [session?.project, request.tool].compactMap { $0 }.joined(separator: "  ·  "),
                symbol: "hand.raised.fill",
                trailing: store.pendingPermissions.count + store.pendingQuestions.count > 1
                    ? AnyView(Text("+\(store.pendingPermissions.count + store.pendingQuestions.count - 1) more")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary))
                    : nil
            )
            if let d = request.diff {
                HStack {
                    Image(systemName: "doc.text").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text(d.path).font(.system(size: 11.5, design: .monospaced)).lineLimit(1).truncationMode(.head)
                    Spacer(minLength: 6)
                    DiffCounts(added: d.added, removed: d.removed)
                }
                DiffBody(diff: d, maxHeight: 220)
            } else {
                CodeBox(text: request.detail ?? request.summary)
            }
            HStack(spacing: 8) {
                CardButton(title: "Deny", style: .destructive) { store.decide(request.id, .deny) }
                if request.canAlways {
                    CardButton(title: "Always") { store.decide(request.id, .always) }
                }
                // Safety: no keyboard shortcut. A permission is only ever granted by a click.
                CardButton(title: "Allow", style: .primary) { store.decide(request.id, .allow) }
            }
            HStack {
                LinkButton(title: "Reply in terminal", icon: "terminal") { store.replyInTerminal(request.id) }
                Spacer()
            }
        }
        .padding(14)
    }
}

// MARK: - Question

/// What Return does inside an "Other" text field of the question card (pure, so it can be tested).
enum QuestionEnter: Equatable {
    case submit                 // everything is answered: send it
    case focus(Int)             // move to the next unanswered question that is in "Other" mode
    case hint(Int)              // the next unanswered question needs a pick with the mouse
    case none                   // nothing typed yet

    /// `answered[i]` = question i has an answer; `otherOn` = questions currently in "Other" mode;
    /// `current` = the question whose field Return was pressed in.
    static func decide(answered: [Bool], otherOn: Set<Int>, current: Int) -> QuestionEnter {
        guard answered.indices.contains(current), answered[current] else { return .none }
        if answered.allSatisfy({ $0 }) { return .submit }
        // next unanswered question after this one, wrapping around
        let n = answered.count
        for step in 1..<max(n, 2) {
            let i = (current + step) % n
            if !answered[i] { return otherOn.contains(i) ? .focus(i) : .hint(i) }
        }
        return .none
    }
}

struct QuestionCard: View {
    @ObservedObject var store: SessionStore
    let request: QuestionRequest
    let session: AgentSession?

    @State private var picks: [Int: Set<String>] = [:]
    @State private var otherOn: Set<Int> = []
    @State private var otherText: [Int: String] = [:]
    @FocusState private var focusedOther: Int?
    /// Short message after Return when another question still needs an answer.
    @State private var hint: String?

    private var questions: [QuestionRequest.Question] { Array(request.questions.prefix(4)) }

    private func answer(_ i: Int) -> String {
        var parts = questions[i].options.map(\.label).filter { picks[i]?.contains($0) == true }
        let o = (otherText[i] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if otherOn.contains(i), !o.isEmpty { parts.append(o) }
        return parts.joined(separator: ", ")
    }

    private var complete: Bool { questions.indices.allSatisfy { !answer($0).isEmpty } }

    /// Return in an "Other" field: submits when everything is answered, otherwise moves on to the next question.
    private func pressedReturn(in i: Int) {
        let answered = questions.indices.map { !answer($0).isEmpty }
        switch QuestionEnter.decide(answered: answered, otherOn: otherOn, current: i) {
        case .submit: submit()
        case .focus(let next): hint = nil; focusedOther = next
        case .hint(let next): hint = "Question \(next + 1) still needs an answer"
        case .none: break
        }
    }

    private func submit() {
        guard complete else { return }
        var out: [String: String] = [:]
        for i in questions.indices { out[questions[i].question] = answer(i) }
        store.answer(request.id, answers: out)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            CardHeader(
                title: "\(agentName(session?.agent ?? .claude)) has a question",
                subtitle: session?.project,
                symbol: "questionmark.bubble.fill",
                trailing: store.pendingPermissions.count + store.pendingQuestions.count > 1
                    ? AnyView(Text("+\(store.pendingPermissions.count + store.pendingQuestions.count - 1) more")
                        .font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary))
                    : nil
            )
            FittedScroll(maxHeight: 290) {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(questions.indices, id: \.self) { i in questionBlock(i) }
                }
            }
            if let hint {
                Text(hint).font(.system(size: 11, weight: .medium)).foregroundStyle(CardTheme.orange).brightness(-0.1)
            }
            HStack(spacing: 8) {
                LinkButton(title: "Reply in terminal", icon: "terminal") { store.replyInTerminal(request.id) }
                Spacer()
                Button(action: submit) {
                    Text("Submit").font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 22).frame(minHeight: 30)
                        .foregroundStyle(CardTheme.charcoal)
                        .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(CardTheme.orange.opacity(complete ? 1 : 0.35)))
                }
                .buttonStyle(.plain)
                .disabled(!complete)
            }
        }
        .padding(14)
    }

    @ViewBuilder private func questionBlock(_ i: Int) -> some View {
        let q = questions[i]
        VStack(alignment: .leading, spacing: 6) {
            if let h = q.header, !h.isEmpty {
                Text(h.uppercased()).font(.system(size: 9.5, weight: .bold)).tracking(0.6).foregroundStyle(CardTheme.orange.opacity(0.95)).brightness(-0.12)
            }
            Text(q.question).font(.system(size: 13, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
            if q.multiSelect {
                Text("Select all that apply").font(.system(size: 10.5)).foregroundStyle(.tertiary)
            }
            ForEach(q.options, id: \.label) { o in
                OptionRow(label: o.label, detail: o.description, multi: q.multiSelect,
                          selected: picks[i]?.contains(o.label) == true) {
                    toggle(i, o.label, multi: q.multiSelect)
                }
            }
            OptionRow(label: "Other", detail: nil, multi: q.multiSelect, selected: otherOn.contains(i)) {
                if otherOn.contains(i) { otherOn.remove(i) } else {
                    otherOn.insert(i)
                    if !q.multiSelect { picks[i] = [] }
                    hint = nil
                    DispatchQueue.main.async { focusedOther = i }     // start typing right away
                }
            }
            if otherOn.contains(i) {
                TextField("Type your answer, then press Return", text: Binding(get: { otherText[i] ?? "" }, set: { otherText[i] = $0; hint = nil }))
                    .textFieldStyle(.roundedBorder).font(.system(size: 12))
                    .focused($focusedOther, equals: i)
                    .onSubmit { pressedReturn(in: i) }
            }
        }
    }

    private func toggle(_ i: Int, _ label: String, multi: Bool) {
        var s = picks[i] ?? []
        if multi {
            if s.contains(label) { s.remove(label) } else { s.insert(label) }
        } else {
            s = [label]
            otherOn.remove(i)
        }
        picks[i] = s
    }
}

struct OptionRow: View {
    let label: String
    let detail: String?
    let multi: Bool
    let selected: Bool
    let tap: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: tap) {
            HStack(alignment: .top, spacing: 9) {
                Image(systemName: multi ? (selected ? "checkmark.square.fill" : "square")
                                        : (selected ? "largecircle.fill.circle" : "circle"))
                    .font(.system(size: 14))
                    .foregroundStyle(selected ? CardTheme.orange : .secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.primary)
                    if let detail, !detail.isEmpty {
                        Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9).padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(selected ? CardTheme.orange.opacity(0.14) : Color.primary.opacity(hover ? 0.08 : 0.04)))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous)
                .stroke(selected ? CardTheme.orange.opacity(0.6) : .clear, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

// MARK: - Finished

struct FinishedCard: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: AgentCardModel
    let session: AgentSession

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            CardHeader(
                title: "\(session.project) finished",
                subtitle: agentName(session.agent),
                symbol: "checkmark.circle.fill",
                tint: CardTheme.green
            )
            if let msg = session.finalMessage, !msg.isEmpty {
                MarkdownLite(text: msg, maxLines: 8)
            }
            HStack(spacing: 8) {
                CardButton(title: "Dismiss") {
                    store.dismissFinished(sessionId: session.id)
                    model.finishedSessionId = nil
                    model.onCollapse()
                }
                CardButton(title: "Open terminal", icon: "arrow.up.forward.app", style: .primary) {
                    store.jumpToTerminal(sessionId: session.id)
                }
            }
        }
        .padding(14)
    }
}

/// Very small markdown: headings, bullets, inline bold/italic/code via AttributedString, first lines only.
struct MarkdownLite: View {
    let text: String
    var maxLines: Int = 8

    private var lines: [String] {
        text.split(separator: "\n", omittingEmptySubsequences: true).prefix(maxLines).map(String.init)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, raw in
                line(raw)
            }
            if text.split(separator: "\n", omittingEmptySubsequences: true).count > maxLines {
                Text("…").foregroundStyle(.tertiary).font(.system(size: 12))
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.primary.opacity(0.05)))
    }

    @ViewBuilder private func line(_ raw: String) -> some View {
        let t = raw.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("#") {
            Text(inline(String(t.drop(while: { $0 == "#" || $0 == " " }))))
                .font(.system(size: 12.5, weight: .semibold))
        } else if t.hasPrefix("- ") || t.hasPrefix("* ") {
            HStack(alignment: .top, spacing: 6) {
                Text("•").foregroundStyle(.secondary)
                Text(inline(String(t.dropFirst(2)))).fixedSize(horizontal: false, vertical: true)
            }
            .font(.system(size: 12))
        } else {
            Text(inline(t)).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func inline(_ s: String) -> AttributedString {
        (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s)
    }
}
