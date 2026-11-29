import Foundation
import CoreGraphics
import simd

// Golden vectors: PetGeometry, PetLogic, PetFlight, SitMotion, CarryPendulum.

func exportGeometry() -> J {
    // project() on a model-space grid
    var proj: [J] = []
    for z in [0.0, 0.5] { for y in stride(from: 0.0, through: 4.0, by: 0.5) { for x in stride(from: -2.0, through: 2.0, by: 0.5) {
        let p = PetGeometry.project(SIMD3(Float(x), Float(y), Float(z)))
        proj.append(.nums([x, y, z, Double(p.x), Double(p.y)]))
    } } }
    // isOverBody on a window-point grid, per head item. Points within a margin of an edge are dropped
    // (Float vs Double rounding would make them flip); the count of dropped points is recorded.
    var sets: [J] = []
    let ids: [String?] = [nil] + headgearBoxesCopy.map { $0.0 }
    for id in ids {
        let rects = headgearRects(for: id)
        PetGeometry.setHeadgear(id)
        let r = PetGeometry.bodyRect
        var pts: [J] = [], dropped = 0
        for yi in stride(from: 0, through: 240, by: 6) { for xi in stride(from: 0, through: 200, by: 5) {
            let p = CGPoint(x: Double(xi), y: Double(yi))
            let dx = (p.x - r.midX) / (r.width / 2), dy = (p.y - r.midY) / (r.height / 2)
            var near = abs(dx * dx + dy * dy - 1) < 0.01
            for q in rects {
                let inX = p.x > q.minX - 0.1 && p.x < q.maxX + 0.1, inY = p.y > q.minY - 0.1 && p.y < q.maxY + 0.1
                if inX && inY && (abs(p.x - q.minX) < 0.1 || abs(p.x - q.maxX) < 0.1 || abs(p.y - q.minY) < 0.1 || abs(p.y - q.maxY) < 0.1) { near = true }
            }
            if near { dropped += 1; continue }
            pts.append(.arr([.int(xi), .int(yi), .int(PetGeometry.isOverBody(p) ? 1 : 0)]))
        } }
        PetGeometry.setHeadgear(nil)
        sets.append(.obj([("headgear", id.map { .str($0) } ?? .null), ("droppedNearEdge", .int(dropped)), ("points", .arr(pts))]))
    }
    // window scale
    var scales: [J] = []
    for s in [0.6, 1.0, 1.6] {
        PetGeometry.scale = CGFloat(s)
        var hits: [J] = []
        for (x, y) in [(100.0, 120.0), (100.0, 10.0), (20.0, 120.0), (100.0, 230.0), (60.0 * s, 100.0 * s), (190.0 * s, 20.0 * s)] {
            hits.append(.arr([.num(x), .num(y), .int(PetGeometry.isOverWindowBody(CGPoint(x: x, y: y)) ? 1 : 0)]))
        }
        scales.append(.obj([("scale", .num(s)), ("windowSize", sz(PetGeometry.windowSize)), ("windowFeet", pt(PetGeometry.windowFeet)),
                            ("windowHead", pt(PetGeometry.windowHead)), ("windowHeadTop", pt(PetGeometry.windowHeadTop)),
                            ("windowBodyRect", rect(PetGeometry.windowBodyRect)), ("isOverWindowBody_x_y_hit", .arr(hits))]))
    }
    PetGeometry.scale = 1
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("projectAbs", .num(1e-3)), ("note", .str("Swift projects in Float (32-bit); use abs 1e-3 window points. isOverBody points near an edge were removed, so the hit flag must match exactly."))])),
        ("projectColumns", .strs(["x", "y", "z", "windowX", "windowY"])),
        ("project", .arr(proj)),
        ("isOverBodyColumns", .strs(["windowX", "windowY", "hit"])),
        ("isOverBody", .arr(sets)),
        ("windowScale", .arr(scales)),
    ])
}

func exportPetLogic() -> J {
    typealias L = PetLogic
    func u(_ s: [CGFloat]) -> [Double] { s.map(Double.init) }
    let speeds: [CGFloat] = [0, 100, 224, 224.999, 225, 226, 600, 1149, 1149.999, 1150, 1500, 1650, 2000, 5000]
    let classify: [J] = speeds.map { s in
        .obj([("speed", .n(s)), ("kind", .str(String(describing: L.classifyRelease(speed: s))))])
    }
    // releaseVelocity: scripted pointer series
    func series(_ name: String, now: Double, _ pts: [(Double, Double, Double)]) -> J {
        let samples = pts.map { L.PointerSample(t: $0.0, p: CGPoint(x: $0.1, y: $0.2)) }
        let v = L.releaseVelocity(samples: samples, now: now)
        return .obj([("name", .str(name)), ("now", .num(now)), ("samples", .arr(pts.map { .nums([$0.0, $0.1, $0.2]) })),
                     ("vx", .n(v.dx)), ("vy", .n(v.dy))])
    }
    var lin: [(Double, Double, Double)] = []
    for i in 0..<8 { let t = 1.0 + Double(i) * 0.012; lin.append((t, 100 + 500 * (t - 1), 300 - 200 * (t - 1))) }
    var fast: [(Double, Double, Double)] = []
    for i in 0..<8 { let t = 2.0 + Double(i) * 0.012; fast.append((t, 50 + 6000 * (t - 2), 100)) }
    let rv: [J] = [
        series("linear", now: 1.084, lin),
        series("linear_stale_newest", now: 1.2, lin),
        series("capped", now: 2.084, fast),
        series("single_sample", now: 1.0, [(1.0, 5, 5)]),
        series("short_span", now: 1.01, [(1.0, 0, 0), (1.01, 10, 0)]),
        series("old_samples_dropped", now: 3.0, [(2.7, 0, 0), (2.9, 40, 40), (2.94, 60, 50), (2.97, 90, 70), (3.0, 120, 90)]),
        series("noisy", now: 5.0, [(4.92, 10, 0), (4.94, 12, 3), (4.96, 30, -2), (4.98, 41, 5), (5.0, 52, 1)]),
    ]
    // fallStep trajectories
    func fall(dt: Double, scale: CGFloat, limit: CGFloat?, y0: CGFloat, v0: CGFloat) -> J {
        var y = y0, v = v0
        var rows: [J] = []
        var landed: Double? = nil
        for i in 1...400 {
            let r = L.fallStep(y: y, v: v, floorY: 0, dt: dt, speedLimit: limit, scale: scale)
            y = r.y; v = r.v
            rows.append(.nums([Double(i), Double(y), Double(v), Double(r.landedSpeed ?? -1)]))
            if let ls = r.landedSpeed { landed = Double(ls); break }
        }
        return .obj([("dt", .num(dt)), ("scale", .n(scale)), ("speedLimit", limit.map { .n($0) } ?? .null),
                     ("y0", .n(y0)), ("v0", .n(v0)), ("landedSpeed", landed.map { .num($0) } ?? .null),
                     ("columns", .strs(["step", "y", "v", "landedSpeed(-1 none)"])), ("rows", .arr(rows))])
    }
    let falls: [J] = [
        fall(dt: 1.0 / 60, scale: 1, limit: nil, y0: 500, v0: 0), fall(dt: 1.0 / 30, scale: 1, limit: nil, y0: 500, v0: 0),
        fall(dt: 1.0 / 60, scale: 1.6, limit: nil, y0: 800, v0: 100), fall(dt: 1.0 / 60, scale: 0.6, limit: nil, y0: 300, v0: 0),
        fall(dt: 1.0 / 60, scale: 1, limit: 90, y0: 400, v0: 0), fall(dt: 1.0 / 60, scale: 1, limit: nil, y0: 3, v0: 50),
    ]
    var hop: [J] = []
    for i in 0...20 { let p = Double(i) / 20 * 1.2 - 0.1
        hop.append(.obj([("progress", .num(p)), ("hopOffset", .n(L.hopOffset(progress: p))), ("hopOffset_scale1.6", .n(L.hopOffset(progress: p, scale: 1.6))), ("easeInOut", .num(L.easeInOut(p)))])) }
    var step: [J] = []
    for (x, t, s, dt) in [(0.0, 100.0, 50.0, 0.5), (0.0, 10.0, 50.0, 0.5), (100.0, 0.0, 45.0, 1.0 / 60), (100.0, 100.0, 45.0, 0.1), (-30.0, -29.0, 55.0, 1.0)] {
        let r = L.stepToward(CGFloat(x), target: CGFloat(t), speed: CGFloat(s), dt: dt)
        step.append(.obj([("x", .num(x)), ("target", .num(t)), ("speed", .num(s)), ("dt", .num(dt)), ("x_out", .n(r.x)), ("arrived", .bool(r.arrived))]))
    }
    var wr: [J] = []
    for vf in [CGRect(x: 0, y: 0, width: 1440, height: 875), CGRect(x: -1920, y: 25, width: 1920, height: 1055), CGRect(x: 0, y: 0, width: 100, height: 100)] {
        let r = L.walkRange(visibleFrame: vf, panelWidth: 200)
        wr.append(.obj([("visibleFrame", rect(vf)), ("panelWidth", .num(200)), ("lo", .n(r.lowerBound)), ("hi", .n(r.upperBound))]))
    }
    var clampCases: [J] = []
    let vf = CGRect(x: 0, y: 25, width: 1440, height: 850)
    for o in [CGPoint(x: -100, y: -50), CGPoint(x: 500, y: 300), CGPoint(x: 3000, y: 3000), CGPoint(x: 1300, y: 20)] {
        let r = L.clampDragOrigin(o, panelSize: CGSize(width: 200, height: 240), visibleFrame: vf, margin: L.dragMargin, floorY: 10)
        clampCases.append(.obj([("origin", pt(o)), ("panelSize", .nums([200, 240])), ("visibleFrame", rect(vf)), ("margin", .n(L.dragMargin)), ("floorY", .num(10)), ("result", pt(r))]))
    }
    let floorYs: [J] = [(0.0, 20.0), (25.0, 33.5), (-300.0, 20.0)].map { (m, f) in
        .obj([("visibleMinY", .num(m)), ("feetY", .num(f)), ("floorY", .n(L.floorY(visibleMinY: CGFloat(m), feetY: CGFloat(f))))]) }
    // nextActivity
    var acts: [J] = []
    for lvl in ActivityLevel.allCases { for roaming in [true, false] {
        var seq: [String] = []
        for i in 0..<40 { seq.append(String(describing: L.nextActivity(roll: Double(i) / 40, roaming: roaming, level: lvl))) }
        acts.append(.obj([("level", .int(lvl.rawValue)), ("roaming", .bool(roaming)), ("rollStep", .num(1.0 / 40)), ("activities", .strs(seq))]))
    } }
    // walkTarget
    var wt: [J] = []
    let range: ClosedRange<CGFloat> = -40...1280
    for x in [-40.0, 0, 600, 1240, 1280] { for (s, p) in [(0.0, 0.0), (0.3, 0.5), (0.7, 0.25), (0.99, 0.99)] {
        let r = L.walkTarget(from: CGFloat(x), range: range, side: s, pos: p)
        wt.append(.obj([("x", .num(x)), ("range", rng(range)), ("side", .num(s)), ("pos", .num(p)), ("target", r.map { .n($0) } ?? .null)]))
    } }
    wt.append(.obj([("x", .num(5)), ("range", .nums([0, 100])), ("side", .num(0.5)), ("pos", .num(0.5)), ("target", L.walkTarget(from: 5, range: 0...100, side: 0.5, pos: 0.5).map { .n($0) } ?? .null)]))
    // sleep / cursor
    var sleep: [J] = []
    for (m, r) in [(0, 0.5), (1, 0.0), (1, 1.0), (5, 0.5), (10, 0.25)] { for lvl in ActivityLevel.allCases {
        let d = L.sleepDelay(minutes: m, roll: r, level: lvl)
        sleep.append(.obj([("minutes", .int(m)), ("roll", .num(r)), ("level", .int(lvl.rawValue)), ("delay", d.isFinite ? .num(d) : .str("infinity"))])) } }
    var sleep2: [J] = []
    for r in [0.0, 0.5, 1.0] { sleep2.append(.obj([("roll", .num(r)), ("delay", .num(L.sleepDelay(roll: r)))])) }
    var should: [J] = []
    for (idle, delay, dist, sc) in [(10.0, 20.0, 500.0, 1.0), (30.0, 20.0, 100.0, 1.0), (30.0, 20.0, 150.0, 1.0), (30.0, 20.0, 240.0, 1.6), (20.0, 20.0, 400.0, 1.0)] {
        should.append(.obj([("idleFor", .num(idle)), ("delay", .num(delay)), ("cursorDistance", .num(dist)), ("scale", .num(sc)),
                            ("shouldSleep", .bool(L.shouldSleep(idleFor: idle, delay: delay, cursorDistance: CGFloat(dist), scale: CGFloat(sc))))])) }
    var notice: [J] = []
    for (d, sc) in [(129.9, 1.0), (130.0, 1.0), (200.0, 1.6), (208.1, 1.6), (0.0, 0.6)] {
        notice.append(.obj([("distance", .num(d)), ("scale", .num(sc)), ("noticesCursor", .bool(L.noticesCursor(distance: CGFloat(d), scale: CGFloat(sc))))])) }
    var active: [J] = []
    for (d, mv) in [(100.0, 2.0), (100.0, 1.0), (149.9, 5.0), (150.0, 5.0), (10.0, 0.0)] {
        active.append(.obj([("distance", .num(d)), ("moved", .num(mv)), ("isCursorActive", .bool(L.isCursorActive(distance: CGFloat(d), moved: CGFloat(mv))))])) }
    var pause: [J] = []
    for lvl in ActivityLevel.allCases { for r in [0.0, 0.5, 1.0] { pause.append(.obj([("level", .int(lvl.rawValue)), ("roll", .num(r)), ("pause", .num(L.pauseDuration(roll: r, level: lvl)))])) } }
    // resizedOrigin
    var rs: [J] = []
    let visible = CGRect(x: 0, y: 25, width: 1440, height: 850)
    for (o, grounded) in [(CGPoint(x: 600, y: 10), true), (CGPoint(x: 600, y: 200), false), (CGPoint(x: -50, y: 900), false), (CGPoint(x: 1400, y: 10), true)] {
        let r = L.resizedOrigin(origin: o, oldFeet: CGPoint(x: 100, y: 20), newFeet: CGPoint(x: 160, y: 32), newSize: CGSize(width: 320, height: 384),
                                visibleFrame: visible, floorY: 5, grounded: grounded)
        rs.append(.obj([("origin", pt(o)), ("oldFeet", .nums([100, 20])), ("newFeet", .nums([160, 32])), ("newSize", .nums([320, 384])), ("visibleFrame", rect(visible)),
                        ("floorY", .num(5)), ("grounded", .bool(grounded)), ("result", pt(r))])) }
    // plan with scripted rolls
    var plans: [J] = []
    let rollSets: [[Double]] = [[0.1, 0.9, 0.3, 0.5, 0.5], [0.1, 0.05, 0.3, 0.5, 0.7], [0.4, 0.5], [0.7, 0.1], [0.9, 0.6], [0.8, 0.2], [0.95, 0.5], [0.2, 0.5, 0.5, 0.5, 0.5]]
    for rolls in rollSets { for lvl in ActivityLevel.allCases { for (roaming, multi) in [(true, true), (true, false), (false, false)] {
        var i = 0
        let pl = L.plan(x: 600, range: -40...1280, roaming: roaming, multiScreen: multi, level: lvl, speedFactor: 1.2, scale: 1.0, roll: { defer { i += 1 }; return i < rolls.count ? rolls[i] : 0.5 })
        plans.append(.obj([("rolls", .nums(rolls)), ("level", .int(lvl.rawValue)), ("roaming", .bool(roaming)), ("multiScreen", .bool(multi)),
                           ("x", .num(600)), ("range", .nums([-40, 1280])), ("speedFactor", .num(1.2)), ("scale", .num(1)),
                           ("rollsConsumed", .int(i)), ("activity", .str(String(describing: pl.activity))), ("duration", .num(pl.duration)),
                           ("targetX", .n(pl.targetX)), ("speed", .n(pl.speed))]))
    } } }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("abs", .num(1e-6)), ("rel", .num(1e-7)), ("note", .str("pass when |a-b| <= abs + rel*|b|; enums and booleans must match exactly"))])),
        ("classifyRelease", .arr(classify)), ("releaseVelocity", .arr(rv)), ("fallStep", .arr(falls)),
        ("hopAndEase", .arr(hop)), ("stepToward", .arr(step)), ("walkRange", .arr(wr)), ("clampDragOrigin", .arr(clampCases)),
        ("floorY", .arr(floorYs)), ("nextActivity", .arr(acts)), ("walkTarget", .arr(wt)), ("sleepDelayMinutes", .arr(sleep)),
        ("sleepDelayRoll", .arr(sleep2)), ("shouldSleep", .arr(should)), ("noticesCursor", .arr(notice)), ("isCursorActive", .arr(active)),
        ("pauseDuration", .arr(pause)), ("resizedOrigin", .arr(rs)),
        ("plan", .obj([("description", .str("PetLogic.plan with roll() returning rolls[i] (0.5 after the list ends); rollsConsumed = how many were drawn, so the ORDER of draws is part of the contract")), ("cases", .arr(plans))])),
    ])
}

func exportFlights() -> J {
    // fixed LCG for inputs (independent of anything in the app)
    var s: UInt64 = 0x1234_5678
    func rnd() -> Double { s = (s &* 6364136223846793005 &+ 1442695040888963407); return Double(s >> 11) / Double(1 << 53) }
    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let scales: [CGFloat] = [1.0, 0.6, 1.6]
    func phaseName(_ p: FlightState.Phase) -> String {
        switch p {
        case .flying: return "flying"
        case .stuckWall(let side): return "stuckWall:\(side)"
        case .stuckCeiling: return "stuckCeiling"
        case .settled: return "settled"
        }
    }
    func evJ(_ e: FlightEvent, frame: Int) -> J {
        switch e {
        case .bounce(let sp, let n): return .obj([("frame", .int(frame)), ("type", .str("bounce")), ("speed", .n(sp)), ("normal", .nums([Double(n.dx), Double(n.dy)]))])
        case .wallSplat(let side): return .obj([("frame", .int(frame)), ("type", .str("wallSplat")), ("side", .int(side))])
        case .ceilingBonk: return .obj([("frame", .int(frame)), ("type", .str("ceilingBonk"))])
        case .settled: return .obj([("frame", .int(frame)), ("type", .str("settled"))])
        }
    }
    var flights: [J] = []
    for n in 0..<200 {
        let scale = scales[n % 3]
        let dt = n < 160 ? 1.0 / 60 : 1.0 / 30
        let floorY = PetLogic.floorY(visibleMinY: visible.minY, feetY: PetGeometry.feetPoint.y * scale)
        let body = CGRect(x: PetGeometry.bodyRect.minX * scale, y: PetGeometry.bodyRect.minY * scale,
                          width: PetGeometry.bodyRect.width * scale, height: PetGeometry.bodyRect.height * scale)
        let b = FlightBounds.make(visibleFrame: visible, body: body, floorY: floorY)
        let x = b.xMin + rnd() * (b.xMax - b.xMin), y = floorY + rnd() * 500
        let sp = 100 + rnd() * 1900, ang = rnd() * 2 * Double.pi
        let v = CGVector(dx: cos(ang) * sp, dy: sin(ang) * sp)
        var st = FlightState(x: CGFloat(x), y: CGFloat(y), velocity: v, bounds: b, scale: scale)
        let init0 = st
        var rows: [J] = [], events: [J] = []
        var frame = 0
        let maxFrames = Int(14 / dt)
        func row() -> J { .arr([.int(frame), .n(st.x), .n(st.y), .n(st.vx), .n(st.vy), .num(st.spin), .str(phaseName(st.phase))]) }
        rows.append(row())
        while st.phase != .settled && frame < maxFrames {
            frame += 1
            for e in PetFlight.step(&st, bounds: b, dt: dt) { events.append(evJ(e, frame: frame)) }
            if frame % 4 == 0 { rows.append(row()) }
        }
        if frame % 4 != 0 { rows.append(row()) }
        flights.append(.obj([("id", .int(n)), ("scale", .n(scale)), ("dt", .num(dt)),
                             ("bounds", .nums([Double(b.xMin), Double(b.xMax), Double(b.floorY), Double(b.yMax)])),
                             ("start", .nums([Double(x), Double(y), Double(v.dx), Double(v.dy)])),
                             ("startAfterClamp", .nums([Double(init0.x), Double(init0.y), Double(init0.vx), Double(init0.vy), init0.spin])),
                             ("frames", .int(frame)), ("events", .arr(events)), ("bouncesCounted", .int(st.bounces)),
                             ("maxImpact", .n(st.maxImpact)), ("finalTime", .num(st.t)), ("rows", .arr(rows))]))
    }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("description", .str("200 throws. Setup per flight: visibleFrame = (0,0,1440,875); floorY = PetLogic.floorY(visibleMinY: 0, feetY: PetGeometry.feetPoint.y * scale); body = PetGeometry.bodyRect scaled by `scale`; bounds = FlightBounds.make(visibleFrame, body, floorY) (given as bounds = [xMin, xMax, floorY, yMax]); state = FlightState(x, y, velocity (vx, vy), bounds, scale) using `start`; then call PetFlight.step(&state, bounds, dt) once per frame with the flight's dt (flights 0-159 dt = 1/60, 160-199 dt = 1/30) until phase is settled. rows are logged at frame 0 and every 4th frame and at the last frame: [frame, x, y, vx, vy, spin, phase]. Events carry the frame they occurred in.")),
        ("tolerance", .obj([("abs", .num(1e-5)), ("rel", .num(1e-6)), ("note", .str("Flights branch on thresholds (bounce vs stick vs settle), so a port must use the same operation order; events and phases must match exactly, numbers within tolerance. If one flight differs only near a threshold, diff that flight first."))])),
        ("rowColumns", .strs(["frame", "x", "y", "vx", "vy", "spin", "phase"])),
        ("launchSpin", .arr([-3000.0, -400, 0, 130, 900, 5000].map { v in .obj([("vx", .num(v)), ("spin", .num(PetFlight.launchSpin(vx: CGFloat(v)))), ("spin_scale1.6", .num(PetFlight.launchSpin(vx: CGFloat(v), scale: 1.6)))]) })),
        ("flights", .arr(flights)),
    ])
}

func exportSitCarry() -> J {
    func sitRow(_ t: Double, _ m: SitMotion, _ p: SitPose) -> J {
        .nums([t, m.progress, m.depth, m.isMoving ? 1 : 0, p.drop, p.lean, p.feetRot, p.flipperSettle, p.squash, p.headPitch, p.eyeOpen, p.breath, p.depth])
    }
    // segments: (seconds, sitting, busy, reduceMotion, dt)
    struct Seg { var secs: Double; var sit: Bool; var busy = false; var rm = false; var dt = 1.0 / 60 }
    let scripts: [(String, [Seg])] = [
        ("sit_hold_stand", [Seg(secs: 1.2, sit: true), Seg(secs: 1.0, sit: true), Seg(secs: 1.0, sit: false)]),
        ("reverse_mid_down", [Seg(secs: 0.35, sit: true), Seg(secs: 0.5, sit: false), Seg(secs: 0.4, sit: true), Seg(secs: 1.0, sit: true)]),
        ("busy_cap", [Seg(secs: 1.0, sit: true), Seg(secs: 1.0, sit: true, busy: true), Seg(secs: 1.0, sit: true)]),
        ("reduce_motion", [Seg(secs: 0.6, sit: true, rm: true), Seg(secs: 0.5, sit: false, rm: true)]),
        ("dt_30hz_and_spike", [Seg(secs: 1.0, sit: true, dt: 1.0 / 30), Seg(secs: 0.5, sit: false, dt: 0.25), Seg(secs: 0.5, sit: false, dt: 0.5)]),
    ]
    var cases: [J] = []
    for (name, segs) in scripts {
        var m = SitMotion()
        var t = 0.0
        var rows: [J] = [], inputs: [J] = []
        for sg in segs {
            let n = Int((sg.secs / sg.dt).rounded())
            inputs.append(.obj([("frames", .int(n)), ("dt", .num(sg.dt)), ("sitting", .bool(sg.sit)), ("busy", .bool(sg.busy)), ("reduceMotion", .bool(sg.rm))]))
            for _ in 0..<n { let p = m.update(dt: sg.dt, sitting: sg.sit, busy: sg.busy, reduceMotion: sg.rm); t += min(max(sg.dt, 0), 0.1); rows.append(sitRow(t, m, p)) }
        }
        cases.append(.obj([("name", .str(name)), ("segments", .arr(inputs)), ("rows", .arr(rows))]))
    }
    // reset
    var m = SitMotion(); _ = m.update(dt: 0.5, sitting: true); m.reset(to: true)
    let afterReset = m.progress
    // non-finite dt
    var m2 = SitMotion(); _ = m2.update(dt: .nan, sitting: true)
    // carry
    struct CSeg { var secs: Double; var vel: Double; var active: Bool; var rm = false; var dt = 1.0 / 60 }
    let cscripts: [(String, [CSeg])] = [
        ("step_right_then_stop", [CSeg(secs: 0.5, vel: 0, active: true), CSeg(secs: 1.0, vel: 700, active: true), CSeg(secs: 1.5, vel: 0, active: true), CSeg(secs: 1.0, vel: 0, active: false)]),
        ("swing", (0..<6).map { CSeg(secs: 0.4, vel: $0 % 2 == 0 ? 500 : -500, active: true) }),
        ("overspeed_and_reduce_motion", [CSeg(secs: 0.8, vel: 5000, active: true), CSeg(secs: 0.8, vel: -5000, active: true, rm: true)]),
        ("dt_30hz_and_spike", [CSeg(secs: 1.0, vel: 400, active: true, dt: 1.0 / 30), CSeg(secs: 1.0, vel: -400, active: true, dt: 0.25)]),
        ("non_finite_inputs", [CSeg(secs: 0.2, vel: .nan, active: true), CSeg(secs: 0.2, vel: .infinity, active: true)]),
    ]
    var ccases: [J] = []
    for (name, segs) in cscripts {
        var c = CarryPendulum()
        var t = 0.0
        var rows: [J] = [], inputs: [J] = []
        for sg in segs {
            let n = Int((sg.secs / sg.dt).rounded())
            inputs.append(.obj([("frames", .int(n)), ("dt", .num(sg.dt)), ("velX", sg.vel.isFinite ? .num(sg.vel) : .str(sg.vel.isNaN ? "nan" : "inf")), ("active", .bool(sg.active)), ("reduceMotion", .bool(sg.rm))]))
            for _ in 0..<n { let r = c.update(dt: sg.dt, velX: sg.vel, active: sg.active, reduceMotion: sg.rm); t += min(sg.dt, 0.1); rows.append(.nums([t, r, c.angle])) }
        }
        ccases.append(.obj([("name", .str(name)), ("segments", .arr(inputs)), ("rows", .arr(rows))]))
    }
    return .obj([
        ("schemaVersion", .int(1)), ("generatedFrom", .str(generatedFromText)),
        ("tolerance", .obj([("abs", .num(1e-8)), ("note", .str("both are filters (exp / spring): frame order and dt must be identical"))])),
        ("sitDescription", .str("SitMotion() fresh; per frame update(dt:, sitting:, busy:, reduceMotion:); segments run in order. Columns of rows: t (sum of clamped dt), progress, depth, isMoving(0/1), then SitPose drop, lean, feetRot, flipperSettle, squash, headPitch, eyeOpen, breath, depth.")),
        ("sitColumns", .strs(["t", "progress", "depth", "isMoving", "drop", "lean", "feetRot", "flipperSettle", "squash", "headPitch", "eyeOpen", "breath", "poseDepth"])),
        ("sit", .arr(cases)),
        ("sitResetToSeatedProgress", .num(afterReset)),
        ("sitNonFiniteDtProgress", .num(m2.progress)),
        ("carryDescription", .str("CarryPendulum() fresh; per frame update(dt:, velX:, active:, reduceMotion:) returns roll. Columns: t, returned roll, angle (before idle sway and weight). Non-finite velX is treated as 0.")),
        ("carryColumns", .strs(["t", "roll", "angle"])),
        ("carry", .arr(ccases)),
    ])
}
