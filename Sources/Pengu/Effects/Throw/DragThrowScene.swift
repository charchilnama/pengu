import CoreGraphics
import CoreText
import Foundation

/// Drag / throw visuals as one overlay scene: HELD (pendulum, moods, shake dizzy), THROW (spin, stretch, ghosts, speed lines,
/// comet sparkles, rocket flame), IMPACTS (squash, dust, stars, ring, comic text), WALL SPLAT / CEILING BONK (stuck) and
/// the dizzy get-up. Ported from tools/brainlab/out/proto/drag-throw.html. The brain creates it on `.pickedUp`, feeds it the
/// `PetMotion` every frame (`feed`) and forwards the window-physics events. Scripted previews (`DragThrowScene.preview`)
/// synthesise the same inputs for the panel stage, where the window cannot move.
///
/// Units: overlay px (400x480, y down = 2x the pt window); speeds that come from the physics are pt/s (x2 for px).
@MainActor
final class DragThrowScene: FallScene {
    override class var id: String { "drag" }
    override class var title: String { "Drag & throw" }
    override class var duration: Double { 4 }

    enum Phase: Equatable { case held, flying, stuckWall, stuckCeiling, recover }

    // MARK: layout (overlay px)
    /// Body ellipse from the model's hit area (px): centre, half sizes; floor contact y and head-top y.
    static let body: (cx: Double, cy: Double, rx: Double, ry: Double, floorY: Double, topY: Double) = {
        let r = PetGeometry.bodyRect
        return (Double(r.midX) * 2, (Double(PetGeometry.panelSize.height) - Double(r.midY)) * 2, Double(r.width), Double(r.height),
                (Double(PetGeometry.panelSize.height) - Double(r.minY)) * 2, (Double(PetGeometry.panelSize.height) - Double(r.maxY)) * 2)
    }()
    static let heldPivot = 200.0, bellyPivot = 136.0, pendLength = 110.0
    /// Soft limit of the pendulum swing (rad): keeps the hanging body inside the window.
    static let pendLimit = 0.5

    // MARK: state
    private(set) var phase = Phase.held
    private(set) var input = DragInput()
    private var prevInput = DragInput()
    private var finished = false
    private var rnd = FXRandom(seed: 99)

    // held
    private var pend = (rot: 0.0, w: 0.0)
    private var axs = 0.0, ays = 0.0, axRaw = 0.0, ayRaw = 0.0
    private var tension = 1.0
    private var shakeDet = ShakeDetector()
    private var heldIdle = 0.0
    private var dizzyUntil = -1.0
    private var mood = DragLogic.HeldMood.calm
    private var moodCand = DragLogic.HeldMood.calm, moodCandT = 0.0
    private(set) var cursorSpeed = 0.0      // pt/s

    // flight / impacts
    private var angle = 0.0, angleW = 0.0
    private var a = 0.0, av = 0.0           // impact squash spring (prototype's `a`)
    private var nrm = (x: 0.0, y: -1.0)     // surface normal, y down (floor = (0, -1))
    private var bounces = 0
    private var rocket = false
    private var flying = false              // a thrown flight is (or was) running
    private var maxImpact = 0.0             // pt/s
    private var lastTextT = -9.0
    private var stuckT = 0.0, stuckSide = 0, slideAcc = 0.0
    private var recoverT = 0.0, recoverDizzy = false
    private var sparkAcc = 0.0
    private var cum = (x: 0.0, y: 0.0)
    private struct Ghost { var cx, cy, ang, a, alpha: Double }
    private var ghosts: [Ghost] = []
    private var ghostAcc = 0.0
    private var impactT = -9.0, impactHit = 0.0
    private var lastSide = 1.0

    // dizzy
    /// True while the pet looks dizzy (spiral eyes + orbiting stars): the brain adds its head wobble.
    private(set) var dizzyActive = false

    // own particles
    private struct Star { var x, y, vx, vy, s, rot, spin, age, life: Double; var color: FXColor }
    private struct Ring { var x, y, age, life, r0, gr, nx, ny: Double }
    private var stars: [Star] = []
    private var rings: [Ring] = []

    // script (previews)
    private struct Seg { var t0, t1: Double; var v0: CGVector; var v1: CGVector; var spin0 = 0.0, spin1 = 0.0; var airborne = true, stuck = false }
    private enum Ev { case thrown(CGVector), bounced(Double, CGVector), wallSplat(Int), ceilingBonk, settled }
    private struct Script { var duration: Double; var segs: [Seg] = []; var events: [(Double, Ev)] = []; var cursor: ((Double) -> (CGVector, Double))? }
    private var script: Script?
    private var scriptT = 0.0
    private var scriptNext = 0
    private var scriptName = ""

    // MARK: setup

    override func setup() { shk = 14 }

    /// Scripted preview for the panel: "drag.held", "drag.dizzy", "throw.fly", "throw.rocket", "throw.wall", "throw.ceiling".
    static func preview(_ name: String) -> DragThrowScene? {
        let s = DragThrowScene()
        s.scriptName = name
        func v(_ x: Double, _ y: Double) -> CGVector { CGVector(dx: x, dy: y) }
        let up = v(0, 1)
        switch name {
        case "drag.held":
            s.script = Script(duration: 3.6, cursor: { t in
                let k = FX.ease(FX.seg(t, 0, 0.4))
                let low = t < 1.5
                return (v(sin(t * 2 * .pi * 0.75) * 420 * k, cos(t * 2 * .pi * 0.75) * (low ? 40 : 140) * k), low ? 18 : 130)
            })
        case "drag.dizzy":
            s.script = Script(duration: 3.9, cursor: { t in
                let k = t < 1.6 ? FX.ease(FX.seg(t, 0, 0.25)) : 0
                return (v(sin(t * 2 * .pi * 3.2) * 520 * k, 0), 40)
            })
        case "throw.fly":
            s.script = Script(duration: 6, segs: [
                Seg(t0: 0, t1: 0.9, v0: v(520, 380), v1: v(480, -205), spin0: 4, spin1: 3.6),
                Seg(t0: 0.9, t1: 1.45, v0: v(430, 230), v1: v(400, -130), spin0: 2.4, spin1: 2),
                Seg(t0: 1.45, t1: 2.1, v0: v(300, 0), v1: v(0, 0), spin0: 1, spin1: 0)],
                events: [(0, .thrown(v(520, 380))), (0.9, .bounced(410, up)), (1.45, .bounced(130, up)), (2.1, .settled)])
        case "throw.rocket":
            s.script = Script(duration: 6, segs: [
                Seg(t0: 0, t1: 0.9, v0: v(1100, 1100), v1: v(1000, 600), spin0: 8, spin1: 6),
                Seg(t0: 0.9, t1: 1.5, v0: v(700, 480), v1: v(620, -130), spin0: 3, spin1: 2.4),
                Seg(t0: 1.5, t1: 2.2, v0: v(380, 0), v1: v(0, 0), spin0: 1.2, spin1: 0)],
                events: [(0, .thrown(v(1100, 1100))), (0.9, .bounced(820, up)), (1.5, .bounced(240, up)), (2.2, .settled)])
        case "throw.wall":
            s.script = Script(duration: 6, segs: [
                Seg(t0: 0, t1: 0.5, v0: v(-700, 150), v1: v(-690, -175), spin0: -5, spin1: -5),
                Seg(t0: 0.5, t1: 1.25, v0: v(0, 0), v1: v(0, -150), airborne: true, stuck: true),
                Seg(t0: 1.25, t1: 1.7, v0: v(60, -150), v1: v(70, -290), spin0: 1.5, spin1: 1.2),
                Seg(t0: 1.7, t1: 2.3, v0: v(40, 0), v1: v(0, 0), spin0: 0.6, spin1: 0)],
                events: [(0, .thrown(v(-700, 150))), (0.5, .wallSplat(-1)), (1.7, .bounced(290, up)), (2.3, .settled)])
        case "throw.ceiling":
            s.script = Script(duration: 6, segs: [
                Seg(t0: 0, t1: 0.4, v0: v(80, 900), v1: v(80, 640), spin0: 0.8, spin1: 0.8),
                Seg(t0: 0.4, t1: 1.1, v0: v(0, 0), v1: v(0, 0), airborne: true, stuck: true),
                Seg(t0: 1.1, t1: 1.85, v0: v(-30, 0), v1: v(-40, -440), spin0: 1.5, spin1: 1.2),
                Seg(t0: 1.85, t1: 2.5, v0: v(-40, 120), v1: v(0, 0), spin0: 0.8, spin1: 0)],
                events: [(0, .thrown(v(80, 900))), (0.4, .ceilingBonk), (1.85, .bounced(440, up)), (2.5, .settled)])
        default: return nil
        }
        if s.script?.cursor != nil { s.phase = .held } else { s.phase = .flying; s.flying = true }
        return s
    }

    /// A live scene for a pet that was just picked up.
    func startHeld() { phase = .held; input.dragging = true }

    override var isFinished: Bool { finished }
    /// Ends the effect now (overlay is cleared by the host).
    func end() { finished = true }

    // MARK: inputs (live)

    /// The brain calls this every frame with the controller's motion, before `update`.
    func feed(_ i: DragInput, dt: Double) {
        if dt > 0 {
            let vx = i.cursorVel.dx * 2, vy = -i.cursorVel.dy * 2          // px/s, y down
            let pvx = input.cursorVel.dx * 2, pvy = -input.cursorVel.dy * 2
            axRaw = FX.clamp((vx - pvx) / max(dt, 1.0 / 120), -6500, 6500)
            ayRaw = FX.clamp((vy - pvy) / max(dt, 1.0 / 120), -6500, 6500)
        }
        prevInput = input
        input = i
    }

    // MARK: events

    func onThrown(_ v: CGVector) {
        let sp = hypot(v.dx, v.dy)
        phase = .flying; flying = true
        rocket = sp >= DragLogic.rocketSpeed
        bounces = 0; maxImpact = 0
        angleW = 0
        av = max(av, 0); a = max(a, 0)
        lastSide = v.dx >= 0 ? 1 : -1
        if let s = DragLogic.launchText(speed: sp, rocket: rocket) {
            let side = -lastSide
            sayHere(s, x: FX.cx + side * 108, y: 66 + (side > 0 ? 0 : 6), force: true)
        }
        ghosts = []
    }

    func onBounced(speed: Double, normal n: CGVector) {
        let hit = speed * 2                                  // px/s
        guard speed >= DragLogic.dustSpeed else { return }
        let nx = Double(n.dx), ny = -Double(n.dy)           // y down
        let surface: DragLogic.Surface = abs(n.dy) > 0.5 ? (n.dy > 0 ? .floor : .ceiling) : .wall
        impact(nx: nx, ny: ny, speed: speed, hit: hit, surface: surface, sticks: false)
        if surface == .floor { bounces += 1 }
    }

    func onWallSplat(side: Int) {
        let sp = max(abs(prevInput.flightVel.dx), abs(input.flightVel.dx), DragLogic.hardImpact)
        stuckSide = side
        let nx = Double(-side)
        phase = .stuckWall; stuckT = 0; slideAcc = 0
        impact(nx: nx, ny: 0, speed: sp, hit: sp * 2, surface: .wall, sticks: true)
        angleW = 0
    }

    func onCeilingBonk() {
        let sp = max(abs(prevInput.flightVel.dy), abs(input.flightVel.dy), DragLogic.hardImpact)
        phase = .stuckCeiling; stuckT = 0
        impact(nx: 0, ny: 1, speed: sp, hit: sp * 2, surface: .ceiling, sticks: true)
        angleW = 0
    }

    func onSettled() {
        guard phase != .held else { return }
        phase = .recover; recoverT = 0
        recoverDizzy = DragLogic.dizzyAfter(impact: maxImpact)
    }

    private func impact(nx: Double, ny: Double, speed: Double, hit: Double, surface: DragLogic.Surface, sticks: Bool) {
        maxImpact = max(maxImpact, speed)
        nrm = (nx, ny)
        av = max(av, min(9, hit * 0.0075))
        impactT = clock; impactHit = hit
        let B = Self.body
        let cp: (Double, Double)
        switch surface {
        case .floor: cp = (B.cx, B.floorY)
        case .ceiling: cp = (B.cx, B.topY)
        case .wall: cp = (B.cx - nx * B.rx, B.cy)
        }
        dust(x: cp.0, y: cp.1, nx: nx, ny: ny, hit: hit)
        if speed >= DragLogic.starburstSpeed { starburst(x: cp.0, y: cp.1, nx: nx, ny: ny, hit: hit) }
        if let s = DragLogic.impactText(speed: speed, surface: surface, sticks: sticks, firstRocketBounce: rocket && bounces == 0 && surface == .floor),
           clock - lastTextT > 0.3 || hit >= 650 {
            // away from the surface, in the top band (never over the face)
            let side = surface == .wall ? nx : -lastSide
            sayHere(s, x: FX.cx + side * 108, y: surface == .ceiling ? 118 : 66, force: false)
        }
    }

    private func sayHere(_ s: DragLogic.Say, x: Double, y: Double, force: Bool) {
        for i in texts.indices { texts[i].dur = min(texts[i].dur, max(0.05, (t - texts[i].t0) / 0.8)) }
        let w = Double(s.text.count) * s.size * 0.62
        let hw = w / 2 + 22 + 6
        say(t, s.text, FX.clamp(x, hw, FX.W - hw), FX.clamp(y, 40, 200), rot: (rnd.next() - 0.5) * 0.25, size: s.size, dur: 0.95)
        lastTextT = clock
    }

    private func dust(x: Double, y: Double, nx: Double, ny: Double, hit: Double) {
        let n = min(9, 2 + Int(hit / 140)), tx = -ny, ty = nx
        for i in 0..<n {
            let side: Double = i % 2 == 1 ? 1 : -1, sp = 60 + rnd.next() * min(260, hit * 0.3)
            let r = 7 + rnd.next() * 7
            particles.emit(FXParticle(kind: .dust, x: x + tx * side * (8 + rnd.next() * 14), y: y + ty * side * (8 + rnd.next() * 14),
                                      vx: tx * side * sp + nx * 20 * rnd.next(), vy: ty * side * sp + ny * (15 + rnd.next() * 40),
                                      r: r * 0.9, age: 0, life: 0.55 + rnd.next() * 0.3))
        }
    }

    private func starburst(x: Double, y: Double, nx: Double, ny: Double, hit: Double) {
        let n = min(8, 4 + Int(hit / 450)), base = atan2(ny, nx)
        let cols = [FXColor(0xffe14d), FXColor(0xff8fc7), FXColor(0x7fd0ff)]
        for i in 0..<n {
            let an = base + (Double(i) / Double(max(1, n - 1)) - 0.5) * 2.5 + (rnd.next() - 0.5) * 0.3, sp = 150 + rnd.next() * 170
            stars.append(Star(x: x + nx * 28, y: y + ny * 28, vx: cos(an) * sp, vy: sin(an) * sp - 40, s: 7 + rnd.next() * 4, rot: rnd.next() * 6,
                              spin: (rnd.next() - 0.5) * 14, age: 0, life: 0.75, color: cols[i % 3]))
        }
        rings.append(Ring(x: x, y: y, age: 0, life: 0.35, r0: 12, gr: 100, nx: nx, ny: ny))
    }

    // MARK: step

    override func fixedStep(_ dt: Double) {
        if script != nil { runScript(dt) }
        let m = input
        // impact squash spring
        av += (-450 * a - 18 * av) * dt
        a = FX.clamp(a + av * dt, -0.3, 0.45)

        switch phase {
        case .held: stepHeld(dt, m)
        case .flying: stepFlying(dt, m)
        case .stuckWall, .stuckCeiling: stepStuck(dt, m)
        case .recover: stepRecover(dt)
        }

        // world: particles and ghosts stay behind while the window flies on
        let wvx = m.flightVel.dx * 2, wvy = -m.flightVel.dy * 2
        if phase == .flying {
            cum.x += wvx * dt; cum.y += wvy * dt
            particles.shift(dx: -wvx * dt, dy: -wvy * dt)
            for i in stars.indices { stars[i].x -= wvx * dt; stars[i].y -= wvy * dt }
        }
        stepParticles(dt)
        dizzyActive = eyeKind() == .dizzy
        buildDrive(m)
    }

    // MARK: held

    private func stepHeld(_ dt: Double, _ m: DragInput) {
        guard m.dragging || script != nil else {
            // never dragged any more but no hand-over event arrived: do not hang around
            heldIdle += dt
            if heldIdle > 0.6 { finished = true }
            return
        }
        heldIdle = 0
        let g = 1800.0, L = Self.pendLength
        let ka = 1 - exp(-dt / 0.02)
        axs += (axRaw - axs) * ka; ays += (ayRaw - ays) * ka
        let f = pend.rot, geff = max(g - ays, g * 0.12)
        let acc = (axs * cos(f) - geff * sin(f)) / L - 1.3 * pend.w
        pend.w = FX.clamp(pend.w + acc * dt, -30, 30)
        pend.rot += pend.w * dt
        if abs(pend.rot) > Self.pendLimit { pend.rot = pend.rot > 0 ? Self.pendLimit : -Self.pendLimit; pend.w *= -0.2 }
        tension = (geff * cos(pend.rot) + L * pend.w * pend.w) / g

        let v = m.cursorVel
        cursorSpeed = hypot(v.dx, v.dy)
        if shakeDet.feed(t: clock, vx: v.dx, vy: v.dy) { dizzyUntil = clock + DragLogic.shakeDizzyHold }
        // mood with a short debounce (no flicker at the thresholds)
        let want = DragLogic.heldMood(height: m.height, speed: cursorSpeed)
        if want != moodCand { moodCand = want; moodCandT = 0 } else { moodCandT += dt }
        if moodCand != mood && moodCandT > 0.12 { mood = moodCand }
    }

    // MARK: flight

    private func stepFlying(_ dt: Double, _ m: DragInput) {
        angle += m.spin * dt
        angle -= (angle / (2 * .pi)).rounded() * 2 * .pi
        let v = m.flightVel, sp = hypot(v.dx, v.dy) * 2
        let B = Self.body
        if sp > 650 && bounces == 0 {
            sparkAcc += dt
            while sparkAcc > 0.026 {
                sparkAcc -= 0.026
                let ux = v.dx * 2 / sp, uy = -v.dy * 2 / sp, b = 40 + rnd.next() * 50, lat = (rnd.next() - 0.5) * 60
                let cols = [FXColor(0xfff6c2), FXColor(0xffd93d), FXColor(0xffffff), FXColor(0xffb3d9)]
                var p = FXParticle(kind: .spark, x: B.cx - ux * (B.rx + b * 0.5) - uy * lat, y: B.cy - uy * (B.ry * 0.6 + b * 0.5) + ux * lat, vx: 0, vy: 0, life: 0.45)
                p.s = 4 + rnd.next() * 4 + sp / 600; p.color = cols[Int(rnd.next() * 4) % 4]
                particles.emit(p)
                if rocket {
                    particles.emit(FXParticle(kind: .smoke, x: B.cx - ux * 66, y: B.cy - uy * 66, vx: -ux * 60 + (rnd.next() - 0.5) * 40, vy: -uy * 60 - 20 + (rnd.next() - 0.5) * 30, r: 6 + rnd.next() * 5, age: 0, life: 0.7))
                }
            }
        }
        // afterimages: one sample per frame while fast
        ghostAcc += dt
        if ghostAcc >= 1.0 / 60 {
            ghostAcc = 0
            if bounces == 0 && sp > 700 {
                ghosts.append(Ghost(cx: cum.x, cy: cum.y, ang: angle, a: max(0, a), alpha: FX.clamp((sp - 500) / 1500, 0.5, 1)))
            } else if !ghosts.isEmpty { ghosts.removeFirst() }
            while ghosts.count > 8 { ghosts.removeFirst() }
        }
    }

    // MARK: stuck

    private func stepStuck(_ dt: Double, _ m: DragInput) {
        stuckT += dt
        angle += (0 - angle) * min(1, dt * 10)
        a += ((stuckT < 0.4 ? 0.34 : 0.14) - a) * min(1, dt * 22); av = 0
        if phase == .stuckWall && stuckT > 0.4 {
            slideAcc += dt
            if slideAcc > 0.125 {
                slideAcc = 0
                let B = Self.body
                particles.emit(FXParticle(kind: .dust, x: B.cx - nrm.x * B.rx, y: B.cy - B.ry * 0.2, vx: nrm.x * 20, vy: -10, r: 5, age: 0, life: 0.4))
            }
        }
        if !m.stuck && (script == nil || stuckT > 0.1) {
            // peeled off (wall) or fell (ceiling): the flight goes on with its spin
            phase = .flying; av = 3.2; angleW = 0
            ghosts = []; bounces = max(bounces, 1)
        }
    }

    // MARK: recover (dizzy get-up)

    private func stepRecover(_ dt: Double) {
        recoverT += dt
        let dur = recoverDizzy ? DragLogic.getUpDizzy : 0.35
        let amp = recoverDizzy ? 0.12 * max(0, 1 - recoverT / dur) : 0
        let tgt = amp * sin(recoverT * 6.5)
        angleW += (-70 * (angle - tgt) - 11 * angleW) * dt
        angle += angleW * dt
        if recoverT > dur && abs(angle) < 0.03 && abs(angleW) < 0.3 && abs(a) < 0.03 { finished = true }
        if recoverT > dur + 1.5 { finished = true }
    }

    // MARK: particles

    private func stepParticles(_ dt: Double) {
        for i in stars.indices {
            stars[i].age += dt
            stars[i].vy += 500 * dt
            let d = exp(-1.8 * dt)
            stars[i].vx *= d; stars[i].vy *= d
            stars[i].x += stars[i].vx * dt; stars[i].y += stars[i].vy * dt
            stars[i].rot += stars[i].spin * dt
            if stars[i].x < 16 || stars[i].x > FX.W - 16 || stars[i].y < 16 || stars[i].y > FX.H - 16 { stars[i].age = stars[i].life }
        }
        stars.removeAll { $0.age >= $0.life }
        for i in rings.indices { rings[i].age += dt }
        rings.removeAll { $0.age >= $0.life }
        particles.cull(width: FX.W, height: FX.H)
    }

    // MARK: script (previews)

    private func runScript(_ dt: Double) {
        guard let sc = script else { return }
        scriptT += dt
        if scriptT >= sc.duration { finished = true; return }
        var i = DragInput()
        if let cur = sc.cursor {
            let (v, h) = cur(scriptT)
            i.dragging = true; i.cursorVel = v; i.height = h
        } else {
            if let s = sc.segs.first(where: { scriptT >= $0.t0 && scriptT < $0.t1 }) {
                let k = (scriptT - s.t0) / (s.t1 - s.t0)
                i.flightVel = CGVector(dx: s.v0.dx + (s.v1.dx - s.v0.dx) * k, dy: s.v0.dy + (s.v1.dy - s.v0.dy) * k)
                i.spin = s.spin0 + (s.spin1 - s.spin0) * k
                i.airborne = s.airborne; i.stuck = s.stuck
            } else if phase == .recover {
                i.airborne = false
            }
        }
        feed(i, dt: dt)
        while scriptNext < sc.events.count && scriptT >= sc.events[scriptNext].0 {
            let e = sc.events[scriptNext].1
            scriptNext += 1
            switch e {
            case .thrown(let v): onThrown(v)
            case .bounced(let s, let n): onBounced(speed: s, normal: n)
            case .wallSplat(let side): onWallSplat(side: side)
            case .ceilingBonk: onCeilingBonk()
            case .settled: onSettled()
            }
        }
        script = sc
    }

    // MARK: eyes / mood

    enum EyeKind: Equatable { case normal, happy, surprised, worried, bonk, dizzy }

    func eyeKind() -> EyeKind {
        if phase == .held {
            if clock < dizzyUntil { return .dizzy }
            switch mood { case .worried: return .worried; case .surprised: return .surprised; case .calm: return .normal }
        }
        if phase == .stuckWall || phase == .stuckCeiling { return stuckT < 0.35 ? .bonk : .dizzy }
        if phase == .recover { return recoverDizzy && recoverT < DragLogic.getUpDizzy ? .dizzy : .normal }
        if clock - impactT < 0.4 && impactHit >= 700 { return .bonk }
        if phase == .flying { return rocket && bounces == 0 ? .bonk : (bounces == 0 ? .happy : .surprised) }
        return .normal
    }

    // MARK: body drive

    private func buildDrive(_ m: DragInput) {
        var d = BodyDrive()
        var e = ReactionPose()
        let B = Self.body
        let kind = eyeKind()
        switch kind {
        case .surprised: e.eyeOpen = 1.15
        case .worried: e.eyeOpen = 1.1
        case .happy: e.happyEyes = 1; e.flipperRaiseL = 0.55; e.flipperRaiseR = 0.55
        default: break
        }
        switch phase {
        case .held:
            d.pivotUp = Self.heldPivot
            let jit = mood == .surprised ? 0.045 * sin(clock * 31) : 0
            d.rot = pend.rot + jit + 0.025 * sin(clock * 1.7)
            d.squash = FX.clamp((tension - 1) * 0.12, -0.04, 0.12)
            e.feetRotL = FX.clamp(axs * 0.00005, -0.3, 0.3); e.feetRotR = e.feetRotL * 0.8
        case .flying, .recover, .stuckWall, .stuckCeiling:
            d.pivotUp = Self.bellyPivot
            d.rot = angle
            if phase == .flying {
                let v = m.flightVel, sp = hypot(v.dx, v.dy) * 2
                if sp > 20 {
                    let ux = v.dx * 2 / sp, uy = -v.dy * 2 / sp
                    let along = abs(sin(angle) * ux - cos(angle) * uy)          // |body-up . velocity dir|
                    d.squash += FX.clamp(sp / 7000, 0, 0.2) * (along * 1.2 - 0.35)
                }
            }
            // impact squash along the normal (in the body's own axes)
            let ky = abs(nrm.x * sin(angle) - nrm.y * cos(angle)), kx = abs(nrm.x * cos(angle) + nrm.y * sin(angle))
            d.squash += -a * ky * 0.9 + 0.3 * a * kx
            d.width = 1 - a * kx * 0.9
            d.squash = FX.clamp(d.squash, -0.38, 0.38); d.width = FX.clamp(d.width, 0.55, 1.2)
            // keep the pressed side on the surface
            var comp = 0.0
            if abs(nrm.x) > 0.5 { comp = max(0, 1 - d.width) * B.rx } else if nrm.y > 0.5 { comp = max(0, -d.squash) * B.ry * 1.9 }
            d.dx = -nrm.x * comp * (abs(nrm.y) < 0.5 ? 1 : 0); d.dy = -nrm.y * comp * (nrm.y > 0.5 ? 1 : 0)
            if kind == .dizzy { e.eyeOpen = 1 }
        }
        drive = d
        extras = e
    }

    // MARK: drawing

    override func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {
        let m = input
        if layer == .behind {
            drawGhosts(ctx)
            if phase == .flying { drawSpeedLines(ctx, vx: m.flightVel.dx * 2, vy: -m.flightVel.dy * 2, intensity: FX.clamp((hypot(m.flightVel.dx, m.flightVel.dy) * 2 - 400) / 2200), behindOnly: true) }
            if phase == .held, mood == .worried {
                let sp = cursorSpeed * 2
                let dx = -m.cursorVel.dx * 2
                var dy = m.cursorVel.dy * 2                                   // wind blows against the motion (y down)
                if sp < 150 { dy -= 150 }
                drawSpeedLines(ctx, vx: dx, vy: dy, intensity: max(FX.clamp(sp / 1100), 0.3), behindOnly: false)
            }
            drawFlame(ctx)
            if dizzyActive { drawDizzyStars(ctx, front: false) }
            drawBurst(ctx, front: false)
        } else {
            drawEyes(ctx)
            if dizzyActive { drawDizzyStars(ctx, front: true) }
            drawBurst(ctx, front: true)
            if phase == .held, mood == .surprised { drawBang(ctx) }
        }
    }

    private func drawGhosts(_ ctx: CGContext) {
        guard phase == .flying, !ghosts.isEmpty else { return }
        let B = Self.body
        // the trail is compressed so the oldest ghost sits at most 64 px from the body (the window is small)
        let far = ghosts.map { hypot(cum.x - $0.cx, cum.y - $0.cy) }.max() ?? 1
        let sc = min(1, 64 / max(far, 1))
        for (i, g) in ghosts.enumerated() {
            let k = Double(i + 1) / Double(ghosts.count)
            var cx = B.cx - (cum.x - g.cx) * sc, cy = B.cy - (cum.y - g.cy) * sc
            let ex = hypot(B.rx * cos(g.ang), B.ry * sin(g.ang)) + 6, ey = hypot(B.rx * sin(g.ang), B.ry * cos(g.ang)) + 6
            cx = FX.clamp(cx, ex, FX.W - ex); cy = FX.clamp(cy, ey, FX.H - ey)
            ctx.saveGState(); ctx.translateBy(x: CGFloat(cx), y: CGFloat(cy)); ctx.rotate(by: CGFloat(g.ang))
            ctx.setAlpha(CGFloat(0.2 * k * g.alpha))
            Art.ellipse(ctx, 0, 0, B.rx * 0.95, B.ry * 0.97); Art.fill(ctx, FXColor(0x2b3350))
            Art.ellipse(ctx, 0, B.ry * 0.12, B.rx * 0.62, B.ry * 0.7); Art.fill(ctx, FXColor(0xe9eef8))
            ctx.restoreGState()
        }
    }

    private func drawSpeedLines(_ ctx: CGContext, vx: Double, vy: Double, intensity I: Double, behindOnly: Bool) {
        guard I > 0.02 else { return }
        let sp = hypot(vx, vy)
        guard sp > 1 else { return }
        let ux = vx / sp, uy = vy / sp, n = Int((4 + I * 8).rounded()), B = Self.body
        ctx.saveGState(); ctx.setLineCap(.round)
        for i in 0..<n {
            let lat = ((Double(i) * 0.618).truncatingRemainder(dividingBy: 1) - 0.5) * 190
            let k = (clock * (1.4 + I) + Double(i) * 0.37).truncatingRemainder(dividingBy: 1), al = sin(k * .pi)
            let along = behindOnly ? (40 + k * 160) : (-150 + k * 300)
            let len = 14 + I * 55 * (0.6 + (Double(i) * 0.31).truncatingRemainder(dividingBy: 0.6))
            let cx = B.cx - ux * along - uy * lat, cy = B.cy - uy * along + ux * lat
            if pow((cx - B.cx) / (B.rx * 0.9), 2) + pow((cy - B.cy) / (B.ry * 0.9), 2) < 1 { continue }
            let ex = cx - ux * len * (behindOnly ? 1 : -1), ey = cy - uy * len * (behindOnly ? 1 : -1)
            if min(cx, ex) < 10 || max(cx, ex) > FX.W - 10 || min(cy, ey) < 10 || max(cy, ey) > FX.H - 10 { continue }
            let a = al * min(1, I + 0.3)
            ctx.beginPath(); ctx.move(to: CGPoint(x: cx, y: cy)); ctx.addLine(to: CGPoint(x: ex, y: ey))
            ctx.setStrokeColor(FXColor(0x5a6fb0, a: 0.7 * a).cg); ctx.setLineWidth(4); ctx.strokePath()
            ctx.beginPath(); ctx.move(to: CGPoint(x: cx, y: cy)); ctx.addLine(to: CGPoint(x: ex, y: ey))
            ctx.setStrokeColor(FXColor.white.alpha(0.85 * a).cg); ctx.setLineWidth(1.8); ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private func drawFlame(_ ctx: CGContext) {
        guard phase == .flying, rocket, bounces == 0 else { return }
        let v = input.flightVel, sp = hypot(v.dx, v.dy) * 2
        guard sp > 800 else { return }
        let ux = v.dx * 2 / sp, uy = -v.dy * 2 / sp, B = Self.body
        let reach = 1 / sqrt(pow(ux / B.rx, 2) + pow(uy / B.ry, 2))      // body radius behind the pet along the flight direction
        let start = reach * 0.8
        var len = 46 + sin(clock * 70) * 9 + sp * 0.02
        // never longer than the room left in the window
        let ex = B.cx - ux * (start + len), ey = B.cy - uy * (start + len)
        if ex < 12 || ex > FX.W - 12 || ey < 12 || ey > FX.H - 12 {
            let kx = ux == 0 ? 1e9 : (ux > 0 ? (B.cx - ux * start - 12) / (ux * 1) : (FX.W - 12 - (B.cx - ux * start)) / (-ux))
            let ky = uy == 0 ? 1e9 : (uy > 0 ? (B.cy - uy * start - 12) / uy : (FX.H - 12 - (B.cy - uy * start)) / (-uy))
            len = max(14, min(len, kx, ky))
        }
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(B.cx - ux * start), y: CGFloat(B.cy - uy * start)); ctx.rotate(by: CGFloat(atan2(uy, ux) + .pi))
        ctx.beginPath(); ctx.move(to: CGPoint(x: 0, y: -17))
        ctx.addQuadCurve(to: CGPoint(x: len, y: 0), control: CGPoint(x: len * 0.5, y: -19))
        ctx.addQuadCurve(to: CGPoint(x: 0, y: 17), control: CGPoint(x: len * 0.5, y: 19)); ctx.closePath()
        Art.fillLinear(ctx, [(0, FXColor(0xfff6c2)), (0.3, FXColor(0xffc24d)), (0.7, FXColor(0xff6a3d)), (1, FXColor(0xff3c3c, a: 0))], .zero, CGPoint(x: len, y: 0))
        Art.ellipse(ctx, len * 0.2, 0, len * 0.18, 6); Art.fill(ctx, FXColor.white.alpha(0.6))
        ctx.restoreGState()
    }

    private func star(_ ctx: CGContext, _ r: Double) {
        ctx.beginPath()
        for i in 0..<10 {
            let an = -Double.pi / 2 + Double(i) * .pi / 5, rr = i % 2 == 1 ? r * 0.45 : r
            let p = CGPoint(x: cos(an) * rr, y: sin(an) * rr)
            i == 0 ? ctx.move(to: p) : ctx.addLine(to: p)
        }
        ctx.closePath()
    }

    private func drawDizzyStars(_ ctx: CGContext, front: Bool) {
        let c = anchors.crown, a0 = clock * 4.2
        let cs = cos(anchors.tilt), sn = sin(anchors.tilt)
        for i in 0..<3 {
            let an = a0 + Double(i) * 2 * .pi / 3
            if (sin(an) > 0) != front { continue }
            let ox = cos(an) * 52, oy = sin(an) * 13 - 12
            let x = Double(c.x) + ox * cs - oy * sn, y = Double(c.y) + ox * sn + oy * cs
            ctx.saveGState(); ctx.translateBy(x: CGFloat(FX.clamp(x, 14, FX.W - 14)), y: CGFloat(FX.clamp(y, 14, FX.H - 14))); ctx.rotate(by: CGFloat(clock * 3 + Double(i)))
            star(ctx, 9)
            ctx.setFillColor(FXColor(0xffe14d).cg); ctx.setStrokeColor(FXColor(0xe0a600).cg); ctx.setLineWidth(1.8); ctx.setLineJoin(.round)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
    }

    /// Stars and the shock ring: the part over the body is drawn BEHIND the penguin (so they never cover the face or body),
    /// the part outside it in front.
    private func drawBurst(_ ctx: CGContext, front: Bool) {
        let B = Self.body
        for r in rings where !front {
            let k = r.age / r.life
            // a ring on the surface: flattened along the normal so it never leaves the window
            let rad = r.r0 + r.gr * k
            ctx.saveGState(); ctx.translateBy(x: CGFloat(r.x), y: CGFloat(r.y)); ctx.rotate(by: CGFloat(atan2(r.ny, r.nx)))
            ctx.beginPath(); Art.ellipse(ctx, 0, 0, rad * 0.3, rad)
            ctx.setStrokeColor(FXColor.white.alpha(0.95 - k).cg); ctx.setLineWidth(CGFloat(6 * (1 - k) + 1)); ctx.strokePath()
            ctx.restoreGState()
        }
        for s in stars {
            let inside = pow((s.x - B.cx) / (B.rx * 0.95), 2) + pow((s.y - B.cy) / (B.ry * 0.95), 2) < 1
            if inside == front { continue }
            let k = s.age / s.life
            ctx.saveGState(); ctx.setAlpha(CGFloat(1 - FX.clamp((k - 0.6) / 0.4)))
            ctx.translateBy(x: CGFloat(s.x), y: CGFloat(s.y)); ctx.rotate(by: CGFloat(s.rot))
            star(ctx, s.s)
            ctx.setFillColor(s.color.cg); ctx.setStrokeColor(Art.ink.cg); ctx.setLineWidth(1.8); ctx.setLineJoin(.round)
            ctx.drawPath(using: .fillStroke)
            ctx.restoreGState()
        }
    }

    /// Eye overlays that replace the 3D eyes (dizzy spirals, bonk chevrons) and the brows of the moods.
    private func drawEyes(_ ctx: CGContext) {
        let kind = eyeKind()
        let eyeWhite = FXColor(0xf4eee4)
        switch kind {
        case .dizzy, .bonk:
            Props.inHeadFrame(ctx, anchors) {
                ctx.setLineCap(.round); ctx.setLineJoin(.round)
                for (i, x) in [-40.5, 40.5].enumerated() {
                    ctx.beginPath(); Art.ellipse(ctx, x, 0, 21, 23); Art.fill(ctx, eyeWhite)
                    ctx.setStrokeColor(FXColor(0x1a1a1a).cg)
                    ctx.beginPath()
                    if kind == .bonk {
                        let s: Double = i == 0 ? 1 : -1
                        ctx.setLineWidth(5)
                        ctx.move(to: CGPoint(x: x - s * 10, y: -9)); ctx.addLine(to: CGPoint(x: x + s * 8, y: 1)); ctx.addLine(to: CGPoint(x: x - s * 10, y: 11))
                    } else {
                        ctx.setLineWidth(2.8)
                        let ph = clock * 9 * (i == 1 ? -1 : 1)
                        var an = 0.0
                        var first = true
                        while an <= 2 * .pi * 2.4 {
                            let r = 1.5 + an * 1.5, p = CGPoint(x: x + cos(an + ph) * r, y: sin(an + ph) * r)
                            if first { ctx.move(to: p); first = false } else { ctx.addLine(to: p) }
                            an += 0.25
                        }
                    }
                    ctx.strokePath()
                }
            }
        case .worried:
            Props.worriedBrows(ctx, anchors, brow: 1, sweat: (clock * 1.3).truncatingRemainder(dividingBy: 1))
        case .surprised:
            Props.inHeadFrame(ctx, anchors) {
                ctx.setLineCap(.round); ctx.setStrokeColor(FXColor(0x1a1a1a).cg); ctx.setLineWidth(4)
                for x in [-40.5, 40.5] {
                    ctx.beginPath(); ctx.addArc(center: CGPoint(x: x, y: -26), radius: 12, startAngle: .pi * 1.2, endAngle: .pi * 1.8, clockwise: false); ctx.strokePath()
                }
            }
        default: break
        }
    }

    /// The yellow "!" next to the head of a pet held low.
    private func drawBang(_ ctx: CGContext) {
        let c = anchors.crown, b = sin(clock * 9) * 2
        let font = CTFontCreateWithName("Arial Rounded MT Bold" as CFString, 40, nil)
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: "!", attributes: [.font: font]))
        let w = Double(CTLineGetTypographicBounds(line, nil, nil, nil))
        ctx.saveGState()
        ctx.translateBy(x: CGFloat(FX.clamp(Double(c.x) + 70, 20, FX.W - 20)), y: CGFloat(Double(c.y) - 18 + b)); ctx.rotate(by: 0.2)
        ctx.textMatrix = CGAffineTransform(scaleX: 1, y: -1)
        ctx.setLineJoin(.round); ctx.setLineWidth(8)
        ctx.setStrokeColor(Art.ink.cg); ctx.setFillColor(FXColor(0xffe14d).cg)
        ctx.textPosition = CGPoint(x: -w / 2, y: 13)
        ctx.setTextDrawingMode(.stroke); CTLineDraw(line, ctx)
        ctx.textPosition = CGPoint(x: -w / 2, y: 13)
        ctx.setTextDrawingMode(.fill); CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
