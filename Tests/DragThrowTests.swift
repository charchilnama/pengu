import CoreGraphics
import Foundation

// Pure-logic tests for the drag / throw visuals: shake detection, held mood, dizzy rule, comic text rules, and the scene
// (scripted previews and randomised real flights from PetFlight): finishes, no NaN, stays inside the 200x240 pt window.
@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ msg: String) { if !ok { failures += 1; print("FAIL:", msg) } }

struct Lcg: RandomNumberGenerator {
    var s: UInt64
    mutating func next() -> UInt64 { s = s &* 6364136223846793005 &+ 1442695040888963407; return s }
}

@MainActor func testShake() {
    func run(hz: Double, amp: Double, seconds: Double, axisY: Bool = false) -> Bool {
        var d = ShakeDetector(); var any = false; var t = 0.0
        while t < seconds {
            let v = sin(t * 2 * .pi * hz) * amp
            if d.feed(t: t, vx: axisY ? 0 : v, vy: axisY ? v : 0) { any = true }
            t += 1.0 / 60
        }
        return any
    }
    check(run(hz: 3.5, amp: 500, seconds: 1.5), "fast shake detected")
    check(run(hz: 3.5, amp: 500, seconds: 1.5, axisY: true), "vertical shake detected")
    check(!run(hz: 0.75, amp: 420, seconds: 6), "slow swing is not a shake")
    check(!run(hz: 4, amp: 120, seconds: 3), "tiny jitter is not a shake")
    check(!run(hz: 1, amp: 800, seconds: 3), "1 Hz swing (2 reversals/s) is not a shake")
    var d = ShakeDetector()
    check(!d.feed(t: 0, vx: 500, vy: 0), "first sample")
    _ = d.feed(t: 0.1, vx: -500, vy: 0); _ = d.feed(t: 0.2, vx: 500, vy: 0)
    check(!d.feed(t: 0.3, vx: -500, vy: 0) == false || d.reversals.count == 3, "3 reversals so far")
    check(d.feed(t: 0.4, vx: 500, vy: 0), "4 reversals within 1 s")
    check(!d.feed(t: 2.0, vx: 0, vy: 0), "old reversals expire")
}

@MainActor func testRules() {
    check(DragLogic.heldMood(height: 10, speed: 0) == .surprised, "low = surprised")
    check(DragLogic.heldMood(height: 50, speed: 100) == .calm, "middle = calm")
    check(DragLogic.heldMood(height: 100, speed: 0) == .worried, "high = worried")
    check(DragLogic.heldMood(height: 10, speed: 450) == .worried, "fast = worried")
    check(DragLogic.dizzyAfter(impact: 325) && !DragLogic.dizzyAfter(impact: 324), "dizzy threshold 325 pt/s")
    check(DragLogic.launchText(speed: 200, rocket: false) == nil, "no launch text when slow")
    check(DragLogic.launchText(speed: 400, rocket: false)?.text == "WHEE!", "WHEE")
    check(DragLogic.launchText(speed: 1300, rocket: true)?.text == "ZOOM!", "ZOOM")
    check(DragLogic.impactText(speed: 100, surface: .floor, sticks: false, firstRocketBounce: false) == nil, "soft hit: no text")
    check(DragLogic.impactText(speed: 300, surface: .floor, sticks: false, firstRocketBounce: false)?.text == "BOING!", "BOING")
    check(DragLogic.impactText(speed: 600, surface: .floor, sticks: false, firstRocketBounce: false)?.text == "BONK!", "BONK")
    check(DragLogic.impactText(speed: 200, surface: .floor, sticks: false, firstRocketBounce: true)?.text == "BONK!", "rocket first hit BONK")
    check(DragLogic.impactText(speed: 400, surface: .wall, sticks: true, firstRocketBounce: false)?.text == "SPLAT!", "SPLAT")
    check(DragLogic.impactText(speed: 400, surface: .ceiling, sticks: true, firstRocketBounce: false)?.text == "BONK!", "ceiling BONK")
}

@MainActor let ctx = CGContext(data: nil, width: 400, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!

/// Checks one frame of a scene: finite pose, body centre and squash inside limits, texts inside the canvas.
@MainActor func checkFrame(_ s: DragThrowScene, _ label: String) {
    let p = s.pose
    let vals = [p.rootX, p.rootY, p.rootRoll, p.squash, p.rootScale, p.rootWidth, p.eyeOpen, p.happyEyes, p.feetRotL, p.feetRotR]
    check(vals.allSatisfy { $0.isFinite }, "\(label): NaN in pose")
    // belly (the rotation pivot) stays near its rest place: only the scene offset moves it
    check(p.squash >= -0.4 && p.squash <= 0.4 && p.rootWidth >= 0.5 && p.rootWidth <= 1.25, "\(label): squash \(p.squash) width \(p.rootWidth)")
    for t in s.texts { check(t.x > 40 && t.x < 360 && t.y > 30 && t.y < 210, "\(label): text '\(t.text)' at \(t.x),\(t.y)") }
    check(s.drive.rot.isFinite && abs(s.drive.dx) < 60 && abs(s.drive.dy) < 80, "\(label): drive \(s.drive.dx), \(s.drive.dy)")
}

@MainActor func drawBoth(_ s: DragThrowScene) {
    ctx.clear(CGRect(x: 0, y: 0, width: 400, height: 480))
    s.draw(ctx, size: CGSize(width: 400, height: 480), anchors: PenguinAnchors(), layer: .behind)
    s.draw(ctx, size: CGSize(width: 400, height: 480), anchors: PenguinAnchors(), layer: .front)
}

@MainActor func testPreviews() {
    for name in ["drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling"] {
        for dt in [1.0 / 30, 1.0 / 60] {
            guard let s = DragThrowScene.preview(name) else { check(false, "preview \(name) missing"); continue }
            var t = 0.0, steps = 0, sawDizzy = false
            while !s.isFinished && t < 12 {
                s.update(dt: dt, anchors: PenguinAnchors())
                t += dt; steps += 1
                checkFrame(s, name)
                sawDizzy = sawDizzy || s.dizzyActive
                if steps % 6 == 0 { drawBoth(s) }
            }
            check(s.isFinished, "\(name): did not finish (t=\(t))")
            check(t > 2 && t < 9, "\(name): length \(t)")
            if name != "drag.held" { check(sawDizzy, "\(name): dizzy never shown") }
            else { check(sawDizzy == false, "drag.held: must not turn dizzy by itself (\(sawDizzy))") }
        }
    }
    check(DragThrowScene.preview("throw.nothing") == nil, "unknown preview")
}

@MainActor func testHeld() {
    let s = DragThrowScene()
    s.startHeld()
    var maxRot = 0.0
    // swing: pointer moves right fast then stops
    for i in 0..<240 {
        var m = DragInput(); m.dragging = true
        let t = Double(i) / 60
        m.cursorVel = CGVector(dx: t < 0.5 ? 900 : 0, dy: 0); m.height = 120
        s.feed(m, dt: 1.0 / 60)
        s.update(dt: 1.0 / 60, anchors: PenguinAnchors())
        maxRot = max(maxRot, abs(s.drive.rot))
        checkFrame(s, "held")
    }
    check(maxRot > 0.1 && maxRot <= DragThrowScene.pendLimit + 0.1, "pendulum swings but stays bounded: \(maxRot)")
    check(abs(s.drive.rot) < 0.12, "pendulum settles: \(s.drive.rot)")
    check(s.eyeKind() == .worried, "held high = worried eyes")
    // shaking -> dizzy, then calm again
    var dizzyAt = -1.0, dizzyEnd = -1.0
    for i in 0..<420 {
        let t = Double(i) / 60
        var m = DragInput(); m.dragging = true; m.height = 40
        m.cursorVel = CGVector(dx: t < 1.5 ? sin(t * 2 * .pi * 3.5) * 500 : 0, dy: 0)
        s.feed(m, dt: 1.0 / 60)
        s.update(dt: 1.0 / 60, anchors: PenguinAnchors())
        if s.dizzyActive && dizzyAt < 0 { dizzyAt = t }
        if dizzyAt >= 0 && !s.dizzyActive && dizzyEnd < 0 { dizzyEnd = t }
    }
    check(dizzyAt >= 0 && dizzyAt < 1.2, "shake turns dizzy within 1.2 s (\(dizzyAt))")
    check(dizzyEnd > 1.5 && dizzyEnd < 4.2, "dizzy ends 1.5 s after the reversals leave the 1 s window (\(dizzyEnd))")
}

@MainActor func testRandomFlights() {
    var rng = Lcg(s: 2026)
    func r(_ a: Double, _ b: Double) -> Double { Double.random(in: a...b, using: &rng) }
    let vf = CGRect(x: 0, y: 0, width: 1440, height: 860)
    let floorY: CGFloat = 40
    let bounds = FlightBounds.make(visibleFrame: vf, body: PetGeometry.bodyRect, floorY: floorY)
    var finishedAll = 0, longest = 0.0, hard = 0, dizzyRuns = 0
    for trial in 0..<300 {
        let ang = r(0, 2 * .pi), sp = r(230, 1650)
        let v = CGVector(dx: cos(ang) * sp, dy: sin(ang) * sp)
        var fs = FlightState(x: r(100, 1300), y: r(40, 700), velocity: v, bounds: bounds)
        let s = DragThrowScene()
        s.startHeld()
        s.onThrown(v)
        var t = 0.0, settledAt = -1.0, sawDizzy = false
        while !s.isFinished && t < 25 {
            let dt = 1.0 / 60
            let events = PetFlight.step(&fs, bounds: bounds, dt: dt)
            var m = DragInput()
            m.airborne = fs.phase != .settled; m.flightVel = CGVector(dx: fs.vx, dy: fs.vy); m.spin = fs.spin
            switch fs.phase { case .stuckWall, .stuckCeiling: m.stuck = true; default: break }
            for e in events {
                switch e {
                case .bounce(let sp, let n): s.onBounced(speed: Double(sp), normal: n)
                case .wallSplat(let side): s.onWallSplat(side: side)
                case .ceilingBonk: s.onCeilingBonk()
                case .settled: m.airborne = false; m.flightVel = .zero; m.spin = 0; s.onSettled(); if settledAt < 0 { settledAt = t }
                }
            }
            s.feed(m, dt: dt)
            s.update(dt: dt, anchors: PenguinAnchors())
            sawDizzy = sawDizzy || s.dizzyActive
            checkFrame(s, "flight \(trial)")
            if Int(t * 60) % 9 == 0 { drawBoth(s) }
            t += dt
        }
        if s.isFinished { finishedAll += 1 } else { print("flight \(trial) did not finish; v=\(v)") }
        longest = max(longest, t)
        if settledAt >= 0 { check(t - settledAt < 3.5, "flight \(trial): effect outlives the settle by \(t - settledAt) s") }
        if sawDizzy { dizzyRuns += 1 }
        if sp > 1000 { hard += 1 }
    }
    check(finishedAll == 300, "all random flights finish (\(finishedAll)/300)")
    check(dizzyRuns > 30, "hard impacts make it dizzy sometimes (\(dizzyRuns) runs)")
    print("flights: finished \(finishedAll)/300, longest \(String(format: "%.1f", longest)) s, dizzy in \(dizzyRuns), fast \(hard)")
}

@main
struct Runner {
    @MainActor static func main() {
        testShake(); testRules(); testPreviews(); testHeld(); testRandomFlights()
        print(failures == 0 ? "PASS drag-throw" : "FAILURES: \(failures)")
        exit(failures == 0 ? 0 : 1)
    }
}
