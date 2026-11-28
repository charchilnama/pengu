import AppKit
import SwiftUI

// Film stills: the REAL card views (AgentCardViews.swift) rendered offscreen at 3x on a transparent background.
// usage: stills <outdir>   (light + dark appearance; files <name>.png and <name>_dark.png)
let now = Date()
let host = SessionHost()
let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "out-stills"
try? FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)

let sPerm = AgentSession(id: "s1", agent: .claude, project: "pengu-app", cwd: "/Users/dev/pengu-app", phase: .waitingPermission,
    steps: [], lastPrompt: "Run the tests", finalMessage: nil,
    startedAt: now.addingTimeInterval(-600), updatedAt: now, host: host)
let sDone = AgentSession(id: "s2", agent: .claude, project: "pengu-app", cwd: "/Users/dev/pengu-app", phase: .finished,
    steps: [], lastPrompt: nil,
    finalMessage: "## Done\nAll **42 tests** pass and the build is green.\n- Fixed the card placement bug\n- Added a regression test",
    startedAt: now.addingTimeInterval(-900), updatedAt: now, host: host)

@MainActor func render(_ name: String, dark: Bool, setup: (SessionStore, AgentCardModel) -> Void) {
    let scale = 3
    let store = SessionStore(); let model = AgentCardModel()
    model.tailX = 220; model.pendingFocus = true
    setup(store, model)
    let pad: CGFloat = 26
    let root = AgentCardRoot(store: store, model: model).padding(pad)
    let hv = NSHostingView(rootView: root)
    let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 640), styleMask: [.borderless], backing: .buffered, defer: false)
    win.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
    win.isOpaque = false; win.backgroundColor = .clear
    win.contentView = hv
    win.alphaValue = 0.01
    win.orderFrontRegardless()
    for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    for _ in 0..<2 {
        win.setContentSize(NSSize(width: hv.fittingSize.width, height: ceil(hv.fittingSize.height)))
        for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }
    hv.layoutSubtreeIfNeeded()
    let b = hv.bounds
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width) * scale, pixelsHigh: Int(b.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    rep.size = b.size
    hv.cacheDisplay(in: b, to: rep)
    let path = "\(outDir)/\(name)\(dark ? "_dark" : "").png"
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    print("wrote", path, rep.pixelsWide, "x", rep.pixelsHigh)
    win.orderOut(nil)
}

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
MainActor.assumeIsolated {
    let perm = PermissionRequest(id: UUID(), sessionId: "s1", tool: "Bash", summary: "swift test", detail: "swift test", diff: nil, canAlways: true, receivedAt: now)
    let q = QuestionRequest.Question(header: "Auth", question: "Which authentication method should we use?",
        options: [.init(label: "OAuth", description: "Sign in with Google or GitHub"), .init(label: "Magic link", description: "Email a one-time link"), .init(label: "Password", description: nil)], multiSelect: false)
    let question = QuestionRequest(id: UUID(), sessionId: "s1", questions: [q], receivedAt: now)
    for dark in [false, true] {
        render("card_permission", dark: dark) { st, _ in st.sessions = [sPerm]; st.pendingPermissions = [perm] }
        render("card_finished", dark: dark) { st, m in st.sessions = [sDone]; m.pendingFocus = false; m.finishedSessionId = "s2" }
        render("card_question", dark: dark) { st, _ in st.sessions = [sPerm]; st.pendingQuestions = [question] }
    }
}
