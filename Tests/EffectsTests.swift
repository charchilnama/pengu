import CoreGraphics
import Foundation

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ msg: String) { if !ok { failures += 1; print("FAIL:", msg) } }

@MainActor func testRope() {
    let r = Rope(12, length: 110)
    r.place(CGPoint(x: 100, y: 0), CGPoint(x: 100, y: 110))
    var worst = 0.0
    for i in 0..<600 {
        r.step(1.0 / 60, a: CGPoint(x: 100, y: 0), b: nil, gravity: 700, damping: 0.985, wind: i < 300 ? 600 : 0)
        for k in 0..<(r.n - 1) { worst = max(worst, abs(hypot(r.p[k + 1].x - r.p[k].x, r.p[k + 1].y - r.p[k].y) - r.seg) / r.seg) }
        for q in r.p { check(q.x.isFinite && q.y.isFinite, "rope NaN") }
    }
    check(worst < 0.08, "rope segment length error \(worst)")
    check(abs(r.polylineLength - r.seg * 11) / (r.seg * 11) < 0.05, "rope total length")
    check(r.p[0].x == 100 && r.p[0].y == 0, "rope pin moved")
    // both ends pinned stays taut and between the pins
    let r2 = Rope(8, length: 100)
    let a = CGPoint(x: 0, y: 0), b = CGPoint(x: 60, y: 80)
    r2.place(a, b)
    for _ in 0..<300 { r2.step(1.0 / 60, a: a, b: b, gravity: 500) }
    check(abs(r2.p[7].x - 60) < 1e-6 && abs(r2.p[7].y - 80) < 1e-6, "rope end pin")
}

@MainActor func testCloth() {
    let c = Cloth(cols: 11, rows: 15, w0: 110, w1: 200, height: 175)
    let pins = (0..<11).map { CGPoint(x: 140 + Double($0) * 12, y: 150) }
    c.initialise(pins: pins)
    for i in 0..<900 {
        let t = Double(i) / 60
        c.step(1.0 / 120, pins: pins, wind: (-1400, sin(t * 3) * 500), gravity: 260, turbulence: 1.1, time: t, limits: (12, 10, 388, 436))
        for q in c.p { check(q.x.isFinite && q.y.isFinite && q.z.isFinite, "cloth NaN"); if !q.x.isFinite { return } }
    }
    for i in 0..<11 { check(abs(c.at(i, 0).x - Double(pins[i].x)) < 1e-9 && abs(c.at(i, 0).y - Double(pins[i].y)) < 1e-9, "cloth pin \(i)") }
    for q in c.p { check(q.x >= 12 && q.x <= 388 && q.y >= 10 && q.y <= 436, "cloth inside limits") }
    // row lengths stay close to their rest length (inextensible-ish)
    let j = 7
    let rowLen = (0..<10).reduce(0.0) { $0 + hypot(c.at($1 + 1, j).x - c.at($1, j).x, c.at($1 + 1, j).y - c.at($1, j).y) }
    let rest = c.dxRow(j) * 10
    check(abs(rowLen - rest) / rest < 0.5, "cloth row stretch \(rowLen) vs \(rest)")
    // drawing does not crash
    let ctx = CGContext(data: nil, width: 400, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    c.draw(ctx, color: FXColor(0xe8365d))
}

@MainActor func testScenes() {
    var anchors = PenguinAnchors()
    for type in FallDirector.all + [SmallDropScene.self] {
        let s = type.init()
        s.live = false
        var t = 0.0, steps = 0
        var maxOff = 0.0
        let ctx = CGContext(data: nil, width: 400, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
        while !s.isFinished && t < type.duration + 2 {
            s.update(dt: 1.0 / 30, anchors: anchors)
            t += 1.0 / 30; steps += 1
            let p = s.pose
            let vals = [p.rootX, p.rootY, p.rootRoll, p.squash, p.rootScale, p.eyeOpen, p.happyEyes, p.gazeX, p.gazeY, p.flipperRaiseL, p.flipperRaiseR]
            check(vals.allSatisfy { $0.isFinite }, "\(type.id): NaN in pose at t=\(t)")
            // body stays inside the 200x240 pt window: root offset (model units x 47 pt) bounded
            // body centre (prototype px): pivot point plus the scene's offset must stay well inside the 400x480 canvas
            let d = s.drive
            let bx = FX.cx + d.dx, by = FX.base - d.pivotUp + d.dy
            maxOff = max(maxOff, abs(bx - FX.cx))
            check(bx > 70 && bx < 330 && by > 120 && by < 420, "\(type.id): body centre leaves the window (\(bx), \(by)) at t=\(t)")
            check(abs(p.rootX * 47) < 100 && p.rootY * 47 > -45 && p.rootY * 47 < 100, "\(type.id): root offset runaway")
            check(p.rootScale > 0.5 && p.rootScale <= 1.01, "\(type.id): scale")
            check(p.squash > -0.4 && p.squash < 0.4, "\(type.id): squash \(p.squash)")
            if steps % 5 == 0 { ctx.clear(CGRect(x: 0, y: 0, width: 400, height: 480)); s.draw(ctx, size: CGSize(width: 400, height: 480), anchors: anchors, layer: .behind); s.draw(ctx, size: CGSize(width: 400, height: 480), anchors: anchors, layer: .front) }
        }
        check(s.isFinished, "\(type.id): timeline did not finish")
        check(abs(t - type.duration) < 0.2, "\(type.id): finished at \(t), expected \(type.duration)")
    }
    anchors.tilt = 0
}

@MainActor func testLiveLanding() {
    // a live scene waits in the air until the window lands, then jumps to its landing and finishes
    for type in FallDirector.all {
        let s = type.init()
        s.live = true
        for _ in 0..<(30 * 20) { s.update(dt: 1.0 / 30, anchors: PenguinAnchors()) }   // 20 s in the air
        check(!s.isFinished, "\(type.id): live scene must wait for the landing")
        check(s.t < type.landTime, "\(type.id): live scene passed its landing time (\(s.t))")
        s.windowLanded()
        var n = 0
        while !s.isFinished && n < 30 * 8 { s.update(dt: 1.0 / 30, anchors: PenguinAnchors()); n += 1 }
        check(s.isFinished, "\(type.id): did not finish after landing")
    }
}

@MainActor func testFittedFall() {
    // The real window (gravity 2400, scene-set speed limit) and a live scene run together. Short falls must not skip the
    // scene: when the window lands the timeline must be near its landing time (compressed intro, plane carry), never
    // the old "jump from ~0.6 s to 3.3 s". Also reports the fall time and the timeline speed-up.
    for type in FallDirector.all {
        for h in [55.0, 75, 100, 150, 250, 400, 700] where CGFloat(h) >= type.minHeight {
            let s = type.init()
            s.live = true
            s.configureLive(height: CGFloat(h))
            var y = CGFloat(h), v: CGFloat = 0, time = 0.0
            let dt = 1.0 / 60
            while y > 0 && time < 30 {
                let lim = s.windowFallLimit()
                v = min(v + 2400 * CGFloat(dt), lim)
                y -= v * CGFloat(dt)
                s.update(dt: dt, anchors: PenguinAnchors())
                time += dt
                check(!s.pose.rootX.isNaN, "NaN")
            }
            let tAtLanding = s.t
            let jump = type.landTime - tAtLanding
            print(String(format: "  fitted %@ h=%.0f: window lands after %.2f s, timeline at %.2f of %.2f (jump %.2f s), scale %.2f",
                         type.id, h, time, tAtLanding, type.landTime, jump, s.timeScale))
            check(time < 30, "\(type.id) h=\(h): window never landed")
            // jumps under ~1.2 s are cosmetic; the old behaviour jumped ~2.7 s for a 55-100 pt drop
            check(jump < 1.3, "\(type.id) h=\(h): jump to the landing is \(jump) s")
            check(tAtLanding <= type.landTime + 1e-6, "\(type.id) h=\(h): timeline passed its landing before the window")
            s.windowLanded()
            var n = 0
            while !s.isFinished && n < 60 * 8 { s.update(dt: dt, anchors: PenguinAnchors()); n += 1 }
            check(s.isFinished, "\(type.id) h=\(h): did not finish after landing")
        }
    }
    // plane carry: the limit moves (it is not a constant hover) and stays finite and non-negative
    let pl = RescuePlaneScene(); pl.live = true; pl.configureLive(height: 200)
    var lo = CGFloat.infinity, hi: CGFloat = 0
    for _ in 0..<(60 * 4) { pl.update(dt: 1.0 / 60, anchors: PenguinAnchors()); let l = pl.windowFallLimit(); lo = min(lo, l); hi = max(hi, l); check(l.isFinite && l >= 0, "carry limit") }
    check(hi > 3 * lo, "plane carry should vary (\(lo)...\(hi))")
}

@MainActor func testPick() {
    check(FallDirector.pick(height: 40, last: nil, roll: 0.5) == nil, "small drop picks no scene")
    check(FallDirector.pick(height: 54.9, last: nil, roll: 0.1) == nil, "below 55 pt")
    for h in stride(from: 55.0, to: 74.0, by: 3.0) {
        for r in stride(from: 0.0, to: 1.0, by: 0.02) {
            check(FallDirector.pick(height: CGFloat(h), last: nil, roll: r) != RescuePlaneScene.self, "plane below 75 pt")
        }
    }
    var sawPlane = false
    for r in stride(from: 0.0, to: 1.0, by: 0.01) {
        if FallDirector.pick(height: 200, last: nil, roll: r) == RescuePlaneScene.self { sawPlane = true }
        check(FallDirector.pick(height: 200, last: RescuePlaneScene.id, roll: r) != RescuePlaneScene.self, "plane twice in a row")
    }
    check(sawPlane, "plane reachable from 75 pt")
    check(FallDirector.named("fall.cool") == CoolDropScene.self && FallDirector.named("fall.plane") == RescuePlaneScene.self
          && FallDirector.named("fall.hat") == PropellerHatScene.self && FallDirector.named("fall.cape") == HeroCapeScene.self, "named")
    check(FallDirector.named("fall.nope") == nil, "unknown name")
}

@MainActor func testAnchors() {
    let a = PenguinAnchors()
    let p = a.local(0, 0)
    check(abs(Double(p.x - a.feet.x)) < 1e-9, "local origin = feet")
    var b = a; b.tilt = .pi / 2
    let q = b.local(0, -100)   // straight up in the penguin frame, rotated 90 degrees clockwise -> points screen right
    check(q.x > b.feet.x + 50, "local follows tilt")
}

@main
struct EffectsTestMain {
    @MainActor static func main() {
        testRope(); testCloth(); testScenes(); testLiveLanding(); testFittedFall(); testPick(); testAnchors()
        if failures == 0 { print("PASS: effects tests") } else { print("FAILED: \(failures) checks"); exit(1) }
    }
}
