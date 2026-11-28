import CoreGraphics
import Foundation

/// 2) Rescue plane: a pilot penguin flies in, a rope with a hook catches a ring on Pengu's head, the plane's acceleration
/// swings it, then it is set down; kiss, hearts and the plane flies off.
final class RescuePlaneScene: FallScene {
    override class var id: String { "plane" }
    override class var title: String { "Rescue plane" }
    override class var duration: Double { 5.5 }
    override class var landTime: Double { 4.7 }
    /// Fallback limit only (the carry below steers the real window each frame).
    override class var fallSpeedLimit: CGFloat { 70 }
    override class var minHeight: CGFloat { 75 }

    private let LD = 4.7, TH = 1.75, sc = 0.9
    private let rope = Rope(12, length: 1)
    private let scarf = Rope(6, length: 1)
    private var ph = 0.0, om = 0.0
    private var hooked = false, hookDone = false, rel = false, rp = false, w1 = false, kiss2 = false, pop = false, h1 = false
    private var px = FX.cx + 340, py = 74.0, vxp = 0.0, axp = 0.0
    private var H = CGPoint(x: FX.cx, y: 100)
    private var Lr = 8.0, lift = 0.0, tilt = 0.0, wave = 0.0, wx = 0.0, wxp = 0.0, pa = 0.0
    private var LrRel = 0.0
    private var vy = 900.0
    private var lastSmoke = -1

    // MARK: carry (the real window follows the scene's own descent profile)

    /// Prototype descent speed (px/s of the virtual world) at timeline `t`: free tumble, catch, hang, set-down.
    private static func profile(_ t: Double, TH: Double = 1.75, LD: Double = 4.7) -> Double {
        t < 0.5 ? 900 : t < TH ? 160 + 740 * exp(-(t - 0.5) * 3.6) : t < 3.95 ? 160 * (1 - FX.seg(t, TH, TH + 0.3)) : t < LD ? 130 * FX.seg(t, 3.95, 4.15) : 0
    }
    /// A little residual descent while it hangs (px/s) so the window never freezes in the air.
    private static let hangDrift = 12.0
    private static let carryTotal: Double = {
        var a = 0.0, t = 0.0
        while t < 4.7 { a += max(profile(t), hangDrift) / 240; t += 1.0 / 240 }
        return a
    }()
    /// Window speed caps (pt/s): fast before the catch (it is falling), gentle once hooked.
    private static let carryCapFall = 420.0, carryCapHooked = 200.0
    private var carry: CGFloat?
    private var sunk = 0.0

    /// The window descends WITH the scene: the same fraction of its drop at the same time as the prototype's world
    /// scrolls, so it lands at `landTime` for any height (a plunge, a jerk at the hook, a hang, a slow set-down).
    /// A fall that cannot keep up (tall drop, speed cap) is caught up smoothly instead of waiting in the air.
    override func liveFallLimit() -> CGFloat? { landed ? nil : carry }
    override func configureLive(height h: CGFloat) {
        super.configureLive(height: h)
        timeScale = 1
        sunk = 0
        carry = CGFloat(min(Self.carryCapFall, Double(h) * 0.9))
    }
    private func stepCarry(_ dt: Double) {
        guard live, !landed, dropHeight > 0 else { return }
        let h = Double(dropHeight)
        let ideal = h * max(Self.profile(t, TH: TH, LD: LD), Self.hangDrift) / Self.carryTotal * 1.05
        let catchUp = max(0, h - sunk) / max(0.35, LD + 0.25 - t)
        let cap = t < TH + 0.3 ? Self.carryCapFall : Self.carryCapHooked
        let v = min(cap, max(ideal, catchUp))
        carry = CGFloat(v)
        sunk += v * dt
    }

    override func setup() {
        scarf.seg = 8
        scarf.place(CGPoint(x: 18, y: -26), CGPoint(x: 58, y: -24))
    }
    private func tumble(_ t: Double) -> Double { (sin(t * 7.3) * 6 + sin(t * 12.7 + 1) * 3) * FX.seg(t, 0.04, 0.3) }

    override func fixedStep(_ dt: Double) {
        let cx = FX.cx
        stepCarry(dt)
        vy = Self.profile(t, TH: TH, LD: LD)
        let wxT = 210 * FX.ease(FX.seg(t, 1.85, 2.8)) * (1 - FX.ease(FX.seg(t, 3.7, 4.55)))
        wx = wxT
        let ax = -(wxT - wxp) / dt; wxp = wxT
        worldVel = (wx, -vy)
        // plane path and attitude
        let pxT: Double
        if t < 0.35 { pxT = cx + 340 } else if t < 4.85 { pxT = cx + 340 * (1 - FX.easeOut(FX.seg(t, 0.35, 1.4))) } else { pxT = cx - (cx + 330) * pow(FX.seg(t, 4.85, 5.5), 2) }
        let vx = (pxT - px) / dt, axpNew = (vx - vxp) / dt; vxp = vx
        axp += (axpNew - axp) * 0.2; px = pxT
        py = 72 + 5 * sin(t * 2.1) + 2 * sin(t * 5.3) + 9 * FX.ease(FX.seg(t, 3.9, 4.7)) - 9 * FX.ease(FX.seg(t, 4.7, 4.9)) - 26 * FX.ease(FX.seg(t, 4.9, 5.5))
        let wag = t > 0.9 && t < 1.2 ? 0.1 * sin((t - 0.9) * 30) * sin(FX.seg(t, 0.9, 1.2) * .pi) : 0
        let tT = FX.clamp(axp * 0.00008, -0.14, 0.2) + 0.02 * sin(t * 2.2) + wag + (t > 4.85 ? 0.14 * FX.seg(t, 4.85, 5.3) : 0) - 0.04 * (wx / 210)
        tilt += (tT - tilt) * FX.clamp(dt * 9)
        H = CGPoint(x: px + (6 * cos(tilt) - 28 * sin(tilt)) * sc, y: py + (6 * sin(tilt) + 28 * cos(tilt)) * sc)
        pa += dt * 40
        wave = (t > 0.9 && t < 2.6) || t > 4.7 ? 1 : 0.1
        // winch: lowers the hook, reels in a little, lowers for the set-down, retracts after release
        lift = 26 * FX.ease(FX.seg(t, TH + 0.05, 2.5)) * (1 - FX.ease(FX.seg(t, 3.9, LD)))
        let Hy = Double(H.y), full = 160 - lift - Hy
        if t < 1.0 { Lr = 8 } else if t < TH { Lr = 8 + (160 - Hy - 8) * FX.easeOut(FX.seg(t, 1.0, TH - 0.05)) } else if t < LD { Lr = max(24, full) }
        else {
            if !rel { rel = true; LrRel = Lr }
            Lr = LrRel + (14 - LrRel) * FX.ease(FX.seg(t, LD + 0.1, LD + 0.55))
        }
        if t >= TH && !hookDone { hookDone = true; hooked = true; body.st.v += 2.3; shake = 1.8; shk = 10; om = 0.25; say(TH, "clink!", cx + 86, 128, rot: 0.1, size: 19, dur: 0.7) }
        if t >= 0.15 && !w1 { w1 = true; say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6) }
        if t >= LD && hooked { hooked = false; touchdown(strength: 3.0); say(LD, "thud!", 62, 436, rot: -0.08, size: 22); om *= 0.2 }
        // pendulum of the hanging penguin (the hook accelerates with the plane)
        if hooked {
            let L = Lr + 92, c = 0.35 + 6 * FX.seg(t, 4.2, LD)
            om += (-(1300 / L) * sin(ph) - (ax / L) * cos(ph) - c * om) * dt
            ph += om * dt
        } else { ph *= 0.8; om *= 0.8 }
        body.st.step(dt, target: t < 1.2 ? 0.06 : 0)
        body.rot.step(dt, target: hooked ? -ph * 0.8 : 0, force: t < 0.9 ? tumble(t) : 0)
        if body.hopStep(dt) { bounceDust() }
        // rope sim
        rope.seg = max(2, Lr) / 11 * (hooked ? 1.012 : 1)
        if !rp { rope.place(H, CGPoint(x: H.x, y: H.y + 8)); rp = true }
        let Rg = CGPoint(x: Double(H.x) + Lr * sin(ph), y: Double(H.y) + Lr * cos(ph))
        // while hooked the rope ends at the real ring on the head (measured crown anchor)
        let ring = CGPoint(x: anchors.crown.x, y: anchors.crown.y + 3)
        if t >= TH - 0.2 && t < TH {
            rope.p[11].x += (Double(ring.x) - rope.p[11].x) * 0.2; rope.p[11].y += (Double(ring.y) - rope.p[11].y) * 0.2
        }
        rope.step(dt, a: H, b: hooked ? Rg : nil, gravity: hooked ? 500 : 1000, damping: 0.97, wind: wx * 2.4)
        drive = BodyDrive(dx: hooked ? Double(Rg.x) - cx : 0, dy: (hooked ? Double(Rg.y) - 160 : 0) + body.hopY, rot: body.rot.x, pivotUp: FX.base - 160, squash: body.st.x, scale: 1)
        scarf.step(dt, a: CGPoint(x: 18, y: -26), b: nil, gravity: 140, damping: 0.9, wind: 900 + wx * 2 - axp * 1.5)

        var e = ReactionPose()
        if t < 0.95 { e.eyeOpen = 1.15; e.gazeY = 0.6 } else if t < 2.15 { e.eyeOpen = 1.12; e.gazeX = -0.2; e.gazeY = 0.8 } else { e.happyEyes = 1 }
        let dang = hooked ? 0.45 : 0
        e.feetRotL = dang; e.feetRotR = dang
        e.flipperRaiseL = hooked ? 0.25 : 0.1; e.flipperRaiseR = e.flipperRaiseL
        extras = e
        wash = (x: px - 54, y: py, vx: 140, vy: 10, amp: px < FX.W + 80 && px > -80 ? 1 : 0)
        let sm = Int(t * 14)
        if t > 0.4 && t < 5.4 && sm != lastSmoke { particles.emit(FXParticle(kind: .smoke, x: px + 92 * sc, y: py + 3, vx: 50 + wx * 0.3, vy: -5, r: 4, life: 0.9)) }
        lastSmoke = sm
        if t >= 4.95 && !kiss2 {
            kiss2 = true
            particles.emit(FXParticle(kind: .kiss, life: 0.55, x0: px - 17 * sc, y0: py - 14 * sc, x1: cx - 92, y1: 176))
        }
        if kiss2 && !pop && t >= 4.95 + 0.55 {
            pop = true
            for i in 0..<3 { particles.emit(FXParticle(kind: .heart, x: cx - 92 + Double(i - 1) * 14, y: 170, vx: Double(i - 1) * 26, vy: -48 - Double(i) * 8, s: 8 - Double(i), life: 0.7, color: FXColor(0xff5a8a))) }
        }
        if t >= LD + 0.08 && !h1 {
            h1 = true
            for (i, p) in [(-72.0, 150.0, 0xff5a8a), (74, 140, 0xff7aa8), (2, 112, 0xff5a8a)].enumerated() {
                particles.emit(FXParticle(kind: .heart, x: cx + p.0, y: p.1, vx: Double(i - 1) * 10, vy: -40, s: 9 - Double(i), life: 0.95, color: FXColor(UInt32(p.2))))
            }
        }
    }

    override func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {
        guard layer == .front else { return }
        let vis = px > -130 && px < FX.W + 150
        let bl = (t * 1000).truncatingRemainder(dividingBy: 1900) < 130 || (t * 1000 + 700).truncatingRemainder(dividingBy: 3100) < 120 ? 1.0 : 0.0
        let lookP = t > 1.2 && t < 4.8 ? 1.0 : 0.0
        Props.harness(ctx, anchors)
        if hooked || (t >= TH - 0.05 && t < LD + 0.2) {
            ctx.beginPath(); Art.circle(ctx, Double(anchors.crown.x), Double(anchors.crown.y) + 3, 7); Art.stroke(ctx, FXColor(0xd8453b), 4)
        }
        if t < 2.15 { Props.worriedBrows(ctx, anchors, brow: t < 0.95 ? 1 : -0.1, sweat: t < 0.95 ? (t * 2.2).truncatingRemainder(dividingBy: 1) : nil) }
        if t >= 1.0 && vis {
            let p = rope.p, q = p[10], e = p[11]
            rope.draw(ctx, width: 3, color: FXColor(0xa8793a))
            PlaneArt.hook(ctx, at: CGPoint(x: e.x, y: e.y), angle: atan2(-(e.x - q.x), e.y - q.y))
        }
        if vis {
            var P = PlaneState(x: px, y: py, tilt: tilt, scale: sc, t: clock)
            P.wave = wave; P.look = lookP; P.blink = bl
            P.kiss = t > 4.82 && t < 5.1 ? sin(FX.seg(t, 4.82, 5.1) * .pi) : 0
            P.wink = t > 5.0 && t < 5.25
            P.scarf = scarf.p
            P.bowK = sin(clock * 16) * (0.4 + abs(wx) / 300)
            P.propA = pa
            PlaneArt.draw(ctx, P)
        }
    }
}
