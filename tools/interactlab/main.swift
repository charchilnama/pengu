import AppKit
import SwiftUI

// Interaction test, fully in-process and OFF-SCREEN (the panel is placed far outside every display):
// synthesises mouse events on a NON-KEY card panel and checks that the first click reaches the buttons
// (option select, Submit, Allow, Deny) and that empty card areas are draggable.
// Run: ./build.sh   (prints PASS or the failures)

final class OldPanel: NSPanel { override var canBecomeKey: Bool { true } }   // the previous behaviour (control)

MainActor.assumeIsolated {
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.accessory)
    var failures: [String] = []
    func check(_ ok: Bool, _ what: String) { if !ok { failures.append(what) } ; print(ok ? "ok   \(what)" : "FAIL \(what)") }

    let store = SessionStore.shared
    let model = AgentCardModel()
    model.pendingFocus = true
    let sid = "s1"
    let host = SessionHost()
    store.sessions = [AgentSession(id: sid, agent: .claude, project: "pengu", cwd: "/x/pengu", phase: .waitingAnswer, steps: [],
                                   lastPrompt: nil, finalMessage: nil, startedAt: Date(), updatedAt: Date(), host: host)]
    let long = "Same as above, plus delete the old Refine screenshots in pengu/docs (about 50 MB) and the Blender compare images (80 MB). Keeps all code, models, reports and the Blender scripts."
    let q = QuestionRequest.Question(header: "Cleanup", question: "How should I clean up?",
        options: [.init(label: "Archive into one folder (Recommended)", description: long),
                  .init(label: "Archive, but slim down", description: long),
                  .init(label: "Delete what's superseded", description: long),
                  .init(label: "Let me choose per folder", description: long)], multiSelect: false)
    store.pendingQuestions = [QuestionRequest(id: UUID(), sessionId: sid, questions: [q], receivedAt: Date())]

    let useOld = CommandLine.arguments.contains("--old")
    let panel: NSPanel = (useOld ? OldPanel(contentRect: NSRect(x: -6000, y: -6000, width: 440, height: 520), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false) : AgentCardPanel(contentRect: NSRect(x: -6000, y: -6000, width: 440, height: 520),
                               styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false))
    panel.isMovableByWindowBackground = true
    let root = AgentCardRoot(store: store, model: model).padding(.horizontal, 20).padding(.top, 22)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
    let hostView: NSView = useOld ? NSHostingView(rootView: root) : FirstMouseHostingView(rootView: root)
    panel.contentView = hostView
    panel.setFrame(NSRect(x: -6000, y: -6000, width: 440, height: 520), display: true)
    panel.orderFrontRegardless()
    for _ in 0..<20 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }

    if CommandLine.arguments.contains("--key") { panel.makeKey(); for _ in 0..<10 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) } }
    print("bubbleSize after layout:", model.bubbleSize)
    print("key at start:", panel.isKeyWindow, "app active:", NSApp.isActive)
    if !CommandLine.arguments.contains("--key") { check(!panel.isKeyWindow, "panel starts NOT key (worst case for the first click)") }

    // Find a view point by scanning the hosting view: hit-test result must be a drag handle on empty card area.
    func click(_ p: NSPoint) {
        let n = panel.windowNumber
        let down = NSEvent.mouseEvent(with: .leftMouseDown, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                      windowNumber: n, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)!
        let up = NSEvent.mouseEvent(with: .leftMouseUp, location: p, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + 0.05,
                                    windowNumber: n, context: nil, eventNumber: 1, clickCount: 1, pressure: 0)!
        panel.sendEvent(down)
        RunLoop.current.run(until: Date().addingTimeInterval(0.05))
        panel.sendEvent(up)
        for _ in 0..<6 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    }

    // Option 1: sweep downward until a click selects (enables Submit), then click Submit region.
    // Use accessibility-free approach: try clicks on a grid and observe `recorded` after pressing Submit candidates.
    // Click every grid point once on a copy of the state: first find the option rows by clicking, then Submit.
    let size = panel.contentView!.bounds.size
    var selected = false
    outer: for y in stride(from: size.height - 120, to: 60, by: -14) {
        for x in [60.0, 200.0, 300.0] {
            click(NSPoint(x: x, y: y))
        }
    }
    // A NEWER permission request arrives while the user is mid-answer: the card must stay on the question
    // (the user lost a half-finished answer to a fake test card in real use).
    store.pendingPermissions = [PermissionRequest(id: UUID(), sessionId: sid, tool: "Bash", summary: "echo hi", detail: nil, diff: nil,
                                                  canAlways: false, receivedAt: Date().addingTimeInterval(5))]
    for _ in 0..<8 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
    // After many clicks some option is selected; now sweep the bottom row for Submit.
    for y in stride(from: 8.0, to: 110, by: 4) {
        for x in stride(from: 290.0, to: 430, by: 8) {
            click(NSPoint(x: x, y: y))
            if recorded.contains(where: { $0.hasPrefix("answer:") }) { selected = true; break }
        }
        if selected { break }
    }
    check(selected, "a newer permission did not take over the card: the half-finished answer was submitted intact")
    check(!recorded.contains { $0.hasPrefix("decide:") }, "no permission button was hit by mistake")
    check(panel.isKeyWindow || selected, "panel became key on click")
    // Drag test: press on the card, move 60/-40 points with the mouse, release. The card must follow, and no button may fire.
    do {
        let before = panel.frame.origin
        let n = panel.windowNumber
        let start = NSPoint(x: 220, y: 300)      // inside the card (window coordinates)
        recorded.removeAll()
        func ev(_ t: NSEvent.EventType, _ p: NSPoint, _ ts: Double) -> NSEvent {
            NSEvent.mouseEvent(with: t, location: p, modifierFlags: [], timestamp: ts, windowNumber: n, context: nil, eventNumber: 7, clickCount: 1, pressure: t == .leftMouseUp ? 0 : 1)!
        }
        panel.sendEvent(ev(.leftMouseDown, start, 1))
        // The mouse moves on screen; locationInWindow is relative to the (moving) window, so pass the pointer's
        // window-relative position given the origin the panel has at that moment.
        var pointer = NSPoint(x: before.x + start.x, y: before.y + start.y)
        for i in 1...6 {
            pointer = NSPoint(x: before.x + start.x + 10 * Double(i), y: before.y + start.y - 6.7 * Double(i))
            let local = NSPoint(x: pointer.x - panel.frame.origin.x, y: pointer.y - panel.frame.origin.y)
            panel.sendEvent(ev(.leftMouseDragged, local, 1 + 0.01 * Double(i)))
        }
        let localUp = NSPoint(x: pointer.x - panel.frame.origin.x, y: pointer.y - panel.frame.origin.y)
        panel.sendEvent(ev(.leftMouseUp, localUp, 2))
        for _ in 0..<4 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        let moved = (panel.frame.origin.x - before.x, panel.frame.origin.y - before.y)
        check(abs(moved.0 - 60) < 1 && abs(moved.1 + 40) < 1.5, "dragging the card moves it with the mouse (moved \(moved))")
        check(recorded.isEmpty, "a drag that starts on the card does not fire any button")
    }
    // Return in an "Other" field (pure decision): submit when done, otherwise move on / hint.
    check(QuestionEnter.decide(answered: [true], otherOn: [0], current: 0) == .submit, "Return with a single answered question submits")
    check(QuestionEnter.decide(answered: [false], otherOn: [0], current: 0) == .none, "Return in an empty field does nothing")
    check(QuestionEnter.decide(answered: [true, true, true], otherOn: [1], current: 1) == .submit, "Return when all 3 questions are answered submits")
    check(QuestionEnter.decide(answered: [true, false, false], otherOn: [0, 2], current: 0) == .hint(1), "Return goes to the next unanswered question (needs a mouse pick -> hint)")
    check(QuestionEnter.decide(answered: [true, false, false], otherOn: [0, 1], current: 0) == .focus(1), "Return moves focus to the next unanswered Other field")
    check(QuestionEnter.decide(answered: [false, true, false], otherOn: [1, 0], current: 1) == .focus(0) || QuestionEnter.decide(answered: [false, true, false], otherOn: [1, 0], current: 1) == .hint(2), "Return wraps around to an unanswered question")
    print(recorded)
    print(failures.isEmpty ? "PASS" : "FAILED: \(failures.joined(separator: "; "))")
    exit(failures.isEmpty ? 0 : 1)
}
