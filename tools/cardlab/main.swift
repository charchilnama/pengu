import AppKit
import SwiftUI

let now = Date()
func step(_ k: AgentStep.Kind, _ t: String, ago: Double, diff: FileDiff? = nil) -> AgentStep {
    AgentStep(id: UUID(), date: now.addingTimeInterval(-ago), kind: k, title: t, detail: nil, diff: diff)
}
let oldSrc = """
import SwiftUI

struct Greeting: View {
    var name: String
    var body: some View {
        Text("Hello, \\(name)")
            .font(.title)
    }
}

struct Footer: View {
    var body: some View { Text("bye") }
}
"""
let newSrc = """
import SwiftUI

struct Greeting: View {
    var name: String
    var excited = false
    var body: some View {
        Text("Hello, \\(name)" + (excited ? "!" : ""))
            .font(.title.weight(.bold))
            .foregroundStyle(.orange)
    }
}

struct Footer: View {
    var body: some View { Text("bye") }
}
"""
let diff = DiffEngine.fromEdit(old: oldSrc, new: newSrc, path: "/Users/me/app/Sources/Greeting.swift")
let host = SessionHost()

let s1 = AgentSession(id: "s1", agent: .claude, project: "moustache-pms", cwd: "/x/moustache-pms", phase: .working,
    steps: [step(.read, "Read ReservationList.tsx", ago: 300), step(.search, "Search \"useReservations\"", ago: 240),
            step(.edit, "Edit Greeting.swift  +\(diff.added) -\(diff.removed)", ago: 90, diff: diff),
            step(.run, "Run npm test -- --watch=false", ago: 20)],
    lastPrompt: "Fix the reservation list so cancelled bookings are hidden by default", finalMessage: nil,
    startedAt: now.addingTimeInterval(-900), updatedAt: now.addingTimeInterval(-20), host: host)
let s2 = AgentSession(id: "s2", agent: .claude, project: "pengu-app", cwd: "/x/pengu-app", phase: .waitingPermission,
    steps: [step(.write, "Write AgentCard.swift  +120", ago: 600)], lastPrompt: "Build the card", finalMessage: nil,
    startedAt: now.addingTimeInterval(-2000), updatedAt: now.addingTimeInterval(-600), host: host)
let s3 = AgentSession(id: "s3", agent: .codex, project: "hoventic_os", cwd: "/x/hoventic_os", phase: .finished,
    steps: [step(.run, "Run prisma migrate dev", ago: 4000)], lastPrompt: nil,
    finalMessage: "## Done\nAdded the **invoice** export endpoint and wired it to the `Billing` page.\n- Migration `add_invoice_pdf` applied\n- 14 tests pass\n- Left the PDF styling for later",
    startedAt: now.addingTimeInterval(-5000), updatedAt: now.addingTimeInterval(-3700), host: host)

@MainActor func render(_ name: String, dark: Bool, setup: (SessionStore, AgentCardModel) -> Void) {
    let store = SessionStore()
    let model = AgentCardModel()
    model.tailX = 250
    model.pendingFocus = true
    setup(store, model)
    let root = AgentCardRoot(store: store, model: model).padding(.horizontal, 20).padding(.top, 22)
        .background(
            LinearGradient(colors: dark ? [Color(red: 0.12, green: 0.14, blue: 0.2), Color(red: 0.25, green: 0.2, blue: 0.3)]
                                         : [Color(red: 0.55, green: 0.7, blue: 0.9), Color(red: 0.95, green: 0.8, blue: 0.7)],
                           startPoint: .topLeading, endPoint: .bottomTrailing))
    let hv = NSHostingView(rootView: root)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    win.contentView = hv
    win.alphaValue = 0.01
    win.orderFrontRegardless()
    for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    let fit = hv.fittingSize
    win.setContentSize(NSSize(width: 440, height: ceil(fit.height)))
    for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    let fit2 = hv.fittingSize
    win.setContentSize(NSSize(width: 440, height: ceil(fit2.height)))
    for _ in 0..<6 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    hv.layoutSubtreeIfNeeded()
    guard let rep = hv.bitmapImageRepForCachingDisplay(in: hv.bounds) else { return }
    hv.cacheDisplay(in: hv.bounds, to: rep)
    let png = rep.representation(using: .png, properties: [:])!
    let path = "out/\(name)-\(dark ? "dark" : "light").png"
    try! png.write(to: URL(fileURLWithPath: path))
    print("wrote", path, Int(hv.bounds.height))
    win.orderOut(nil)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)

MainActor.assumeIsolated {
    let perm = PermissionRequest(id: UUID(), sessionId: "s2", tool: "Bash", summary: "rm -rf node_modules && npm install",
        detail: "rm -rf node_modules && npm install --legacy-peer-deps\n&& npm run build -- --mode production", diff: nil, canAlways: true, receivedAt: now)
    let permEdit = PermissionRequest(id: UUID(), sessionId: "s1", tool: "Edit", summary: diff.path, detail: nil, diff: diff, canAlways: false, receivedAt: now)
    let q1 = QuestionRequest.Question(header: "Auth", question: "Which authentication method should we use?",
        options: [.init(label: "OAuth", description: "Sign in with Google or GitHub"), .init(label: "Magic link", description: "Email a one-time link"), .init(label: "Password", description: nil)], multiSelect: false)
    let q2 = QuestionRequest.Question(header: "Extras", question: "Which features do you want?",
        options: [.init(label: "Dark mode", description: nil), .init(label: "Export to PDF", description: "Uses the invoice template")], multiSelect: true)
    let question = QuestionRequest(id: UUID(), sessionId: "s1", questions: [q1, q2], receivedAt: now)

    for dark in [false, true] {
        render("overview", dark: dark) { st, _ in st.sessions = [s1, s2, s3] }
        // A closed / collapsed response: the Agents window shows it waiting, one tap to answer.
        render("overview-waiting", dark: dark) { st, m in
            st.sessions = [s1, s2, s3]; st.pendingQuestions = [question]; m.pendingFocus = false
        }
        render("empty", dark: dark) { _, _ in }
        render("detail", dark: dark) { st, m in st.sessions = [s1]; m.nav = .detail("s1") }
        render("diff", dark: dark) { st, m in st.sessions = [s1]; m.nav = .diff("s1", s1.steps[2].id) }
        render("permission-bash", dark: dark) { st, _ in st.sessions = [s1, s2]; st.pendingPermissions = [perm] }
        render("permission-edit", dark: dark) { st, _ in st.sessions = [s1, s2]; st.pendingPermissions = [permEdit, perm] }
        render("question", dark: dark) { st, _ in st.sessions = [s1]; st.pendingQuestions = [question] }
        render("finished", dark: dark) { st, m in st.sessions = [s3]; m.finishedSessionId = "s3" }
    }
}
