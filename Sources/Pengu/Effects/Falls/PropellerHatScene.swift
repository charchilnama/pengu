import CoreGraphics
import Foundation

/// 3) Propeller hat: sparkles gather, the hat drops on with a bounce, the rotor spools up and slows the fall
/// (downwash streaks stay outside the face), then the hat pops off as a projectile and bounces on the floor.
final class PropellerHatScene: FallScene {
    override class var id: String { "hat" }
    override class var title: String { "Propeller hat" }
    override class var duration: Double { 4.4 }
    override class var landTime: Double { 3.0 }
    override class var fallSpeedLimit: CGFloat { 110 }

    private enum HatState { case wait, fall, worn, fly, rest }
    private let LD = 3.0, TP = 3.2
    private var st = HatState.wait
    private var hx = FX.cx, hy = 66.0, hvx = 0.0, hvy = 0.0, hrot = 0.0, hom = 0.0, hang = 0.0, hsc = 0.0, hrom = 0.0
    private var ht = Spring(110, 6), off = Spring(520, 22), wb = Spring(320, 3.4)
    private var didLand = false, w1 = false, w2 = false
    private var spool = 0.0, spoolDown = 1.0
    private var vy = 900.0
    private func tumble(_ t: Double) -> Double { (sin(t * 7.3) * 6 + sin(t * 12.7 + 1) * 3) * FX.seg(t, 0.04, 0.3) }

    override func fixedStep(_ dt: Double) {
        let cx = FX.cx
        if t >= 0.15 && !w1 { w1 = true; say(0.15, "whoosh!", 78, 84, rot: -0.12, size: 20, dur: 0.6) }
        // anticipation: sparkles gather where the hat will appear
        if t >= 0.28 && t < 0.5 && Int(t * 60 + 0.5) % 4 == 0 {
            let a = particles.rng.next() * 6.28
            spark(cx + cos(a) * 54, 64 + sin(a) * 40, 6, vx: -cos(a) * 190, vy: -sin(a) * 190, life: 0.26)
        }
        if t >= 0.5 && st == .wait {
            st = .fall; hx = cx; hy = 64; hvy = 0
            particles.emit(FXParticle(kind: .smoke, x: cx, y: 64, r: 14, life: 0.5))
            for i in 0..<6 { let a = Double(i) * 1.05; spark(cx + cos(a) * 30, 64 + sin(a) * 22, 7, vx: cos(a) * 90, vy: sin(a) * 90, life: 0.45) }
        }
        let headP = CGPoint(x: anchors.crown.x, y: anchors.crown.y)
        if st == .fall || st == .worn { hsc = min(1, hsc + dt * 9) }
        if st == .fall {
            hvy += 2700 * dt; hy += hvy * dt
            let ty = Double(headP.y) + 6
            if hy >= ty {
                hy = ty
                if hvy > 200 {
                    st = .worn; hvy = 0; off.x = -9; off.v = -60; ht.v += 2.2
                    body.st.x = -0.05; body.st.v = -2.0; body.rot.v += 0.9; shake = 1.4; shk = 14
                    say(t, "plop!", cx + 88, 100, rot: 0.1, size: 19, dur: 0.7)
                }
            }
        }
        spool = FX.ease(FX.seg(t, 0.95, 1.75))
        spoolDown = t < LD ? 1 : 1 - FX.seg(t, LD, LD + 0.45)
        let target = 44 * spool * spoolDown, dom = (target - hom) * FX.clamp(dt * 7)
        hom += dom; hang += hom * dt
        let dacc = dom / dt
        if t >= 1.0 && !w2 { w2 = true; say(1.0, "whirrr", 60, 128, rot: -0.1, size: 19, dur: 0.75) }
        if t >= LD && !didLand { didLand = true; touchdown(strength: 3.0); off.v += -80 }
        if t >= TP && st == .worn {
            st = .fly; hvx = 70; hvy = -380; hrom = 7.7; shake = 1; shk = 14; body.st.v -= 1.0; body.rot.v -= 0.5
            say(TP, "pop!", cx - 86, 120, rot: -0.12, size: 20, dur: 0.6)
            particles.emit(FXParticle(kind: .smoke, x: Double(headP.x), y: Double(headP.y), vy: -10, r: 10, life: 0.4))
            for i in 0..<5 { spark(Double(headP.x) + Double(i - 2) * 14, Double(headP.y) - 6, 6, vx: Double(i - 2) * 40, vy: -60, life: 0.4) }
        }
        vy = t < 0.76 ? 900 : t < LD - 0.03 ? 170 + 730 * exp(-(t - 0.76) * 5.5) : 170 * (1 - FX.seg(t, LD - 0.03, LD))
        if t >= LD { vy = 0 }
        worldVel = (0, -vy)
        let worn = st == .worn
        let wob = worn ? 0.03 * sin(clock * 5.5) * spool : 0
        body.st.step(dt, target: t < 0.5 ? 0.06 : (worn && t < LD) ? 0.04 * spool : 0)
        body.rot.step(dt, target: wob, force: (t < 0.76 ? tumble(t) : 0) + (worn ? -0.015 * dacc : 0))
        if body.hopStep(dt) { bounceDust() }
        drive = BodyDrive(dx: 0, dy: body.hopY, rot: body.rot.x, pivotUp: 144, squash: body.st.x, scale: 1)

        var e = ReactionPose()
        if t < 0.76 { e.eyeOpen = 1.15; e.gazeY = 0.8; e.flipperRaiseL = 0.8; e.flipperRaiseR = 0.8 }
        else if t < 1.0 { e.eyeOpen = 1.1; e.gazeY = 0.9 }
        else { e.happyEyes = 1 }
        e.feetRotL = worn ? 0.4 : 0; e.feetRotR = e.feetRotL
        extras = e
        if worn {
            off.step(dt, target: 0)
            ht.step(dt, target: 0, force: 2.2 * sin(clock * 8.1) * spool)
            wb.step(dt, target: 0, force: 16 * sin(clock * 13) * spool * (t < LD ? 1 : 0))
            hx = Double(headP.x); hy = Double(headP.y) + 6 + off.x; hrot = anchors.tilt + ht.x
        }
        if st == .fly {
            hvy += 1700 * dt; hx += hvx * dt; hy += hvy * dt; hrot += hrom * dt
            let gy = FX.base - 4
            if hy >= gy {
                hy = gy
                if hvy > 90 {
                    hvy = -hvy * 0.38; hvx *= 0.75; hrom *= 0.5
                    particles.dust(x: hx, y: FX.base + 3, dir: 1, n: 2, scale: 0.7); particles.dust(x: hx, y: FX.base + 3, dir: -1, n: 2, scale: 0.7)
                    shake = max(shake, 1)
                } else { hvy = 0; st = .rest }
            }
        }
        if st == .rest {
            hvx *= 0.9; hx += hvx * dt
            let tg = (hrot / 6.2832).rounded() * 6.2832 + 0.16
            hrot += (tg - hrot) * FX.clamp(dt * 9)
        }
        if st == .fly || st == .rest { hom *= exp(-dt * 1.6) }
        wash = worn && spool > 0.2 ? (x: hx, y: hy - 50, vx: 0, vy: 260, amp: 1) : nil
    }

    override func drawLayer(_ ctx: CGContext, layer: OverlayLayer) {
        let cx = FX.cx
        let fade = 1 - FX.seg(t, Self.duration - 0.4, Self.duration - 0.05)
        let sp = spool * spoolDown, worn = st == .worn
        let flying = (st == .fly || st == .rest) && hy < 335
        if layer == .behind {
            // downwash: curving air streaks that peel outward, behind Pengu and away from the face
            if worn && sp > 0.15 {
                ctx.setLineCap(.round)
                for i in 0..<6 {
                    let k = (clock * 1.5 + Double(i) * 0.17).truncatingRemainder(dividingBy: 1), s = i % 2 == 1 ? 1.0 : -1.0
                    let xx = cx + s * (112 + Double(i >> 1) * 22 + k * 22), yy = hy - 30 + k * 230
                    ctx.beginPath(); ctx.move(to: CGPoint(x: xx, y: yy)); ctx.addQuadCurve(to: CGPoint(x: xx + s * 3, y: yy + 30), control: CGPoint(x: xx + s * 8, y: yy + 14))
                    Art.stroke(ctx, FXColor.white.alpha(0.6 * sin(k * .pi) * sp), 2.4)
                }
            }
            if flying { drawHat(ctx, fade) }
        } else if !flying && st != .wait { drawHat(ctx, fade) }
        if layer == .front && t < 1.0 { Props.worriedBrows(ctx, anchors, brow: t < 0.76 ? 1 : -0.2, sweat: t < 0.76 ? (t * 2.2).truncatingRemainder(dividingBy: 1) : nil) }
    }

    private func drawHat(_ ctx: CGContext, _ fade: Double) {
        ctx.saveGState(); ctx.setAlpha(CGFloat(fade))
        ctx.translateBy(x: CGFloat(hx), y: CGFloat(hy)); ctx.rotate(by: CGFloat(hrot))
        let pop = st == .fall ? FX.backOut(FX.clamp(hsc)) : 1
        let k = anchors.scale
        ctx.scaleBy(x: CGFloat(pop * k), y: CGFloat(pop * k * (1 + min(0.1, max(-0.12, off.x * 0.012)))))
        func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        let stroke = FXColor(0x4a3a60)
        ctx.beginPath(); Art.ellipse(ctx, 0, 2, 48, 10); Art.shadow(ctx, alpha: 0.3, blur: 7, dy: 4); ctx.setFillColor(FXColor(0xcccccc).cg); ctx.fillPath(); Art.noShadow(ctx)
        let dome = { ctx.addArc(center: pt(0, 0), radius: 1, startAngle: 0, endAngle: 0, clockwise: false)
            ctx.saveGState(); ctx.translateBy(x: 0, y: 0); ctx.restoreGState()
            ctx.move(to: pt(-46, 0)); ctx.addCurve(to: pt(46, 0), control1: pt(-46, -42), control2: pt(46, -42)); ctx.closePath() }
        ctx.saveGState()
        ctx.beginPath(); dome(); ctx.clip()
        let cols = [FXColor(0xff5a7a), FXColor(0xffd93d), FXColor(0x4da3ff), FXColor(0x4cc38a)]
        for i in 0..<4 {
            let x0 = -46 + Double(i) * 23
            ctx.beginPath(); ctx.addRect(CGRect(x: x0, y: -34, width: 24, height: 36))
            Art.fillLinear(ctx, [(0, cols[i].mixed(.black, 0.2)), (0.5, cols[i].mixed(.white, 0.2)), (1, cols[i].mixed(.black, 0.3))], pt(x0, 0), pt(x0 + 23, 0))
        }
        ctx.beginPath(); ctx.addRect(CGRect(x: -48, y: -34, width: 96, height: 38))
        Art.fillLinear(ctx, [(0, FXColor.white.alpha(0.3)), (0.6, FXColor.white.alpha(0)), (1, FXColor(0x000028, a: 0.28))], pt(0, -34), pt(0, 2))
        let sx = FX.clamp(-17 - hrot * 70, -34, 10)
        ctx.beginPath(); Art.ellipse(ctx, sx, -21, 9, 16, rot: 0.5); Art.fillRadial(ctx, [(0, FXColor.white.alpha(0.85)), (1, FXColor.white.alpha(0))], pt(sx, -21), 0, 18)
        Art.flat(ctx, FXColor.white.alpha(0.9)) { Art.ellipse(ctx, sx - 1, -24, 2.6, 5.5, rot: 0.5) }
        ctx.restoreGState()
        ctx.beginPath(); dome(); Art.stroke(ctx, stroke, 1.8)
        Art.shape(ctx, [(0, FXColor(0xff9ec4)), (1, FXColor(0xe0457f))], pt(0, -4), pt(0, 10), stroke: stroke, lw: 1.8) { ctx.addPath(CGPath(roundedRect: CGRect(x: -50, y: -3, width: 100, height: 13), cornerWidth: 6, cornerHeight: 6, transform: nil)) }
        Art.flat(ctx, FXColor.white.alpha(0.55)) { ctx.addPath(CGPath(roundedRect: CGRect(x: -40 + FX.clamp(-hrot * 70, -10, 10), y: -1, width: 34, height: 3), cornerWidth: 2, cornerHeight: 2, transform: nil)) }
        Art.shape(ctx, [(0, FXColor(0xf0f0f5)), (1, FXColor(0x9aa0ac))], pt(-4, 0), pt(4, 0), stroke: stroke, lw: 1.8) { ctx.addRect(CGRect(x: -3.5, y: -48, width: 7, height: 17)) }
        // rotor
        ctx.saveGState(); ctx.translateBy(x: 0, y: -48); ctx.rotate(by: CGFloat(wb.x * 0.5))
        let bl = 66.0, fast = hom > 14
        if fast {
            ctx.beginPath(); Art.ellipse(ctx, 0, -2, bl, 8)
            Art.fillRadial(ctx, [(0, FXColor(0x50506e, a: 0.26)), (0.8, FXColor(0xffe6a0, a: 0.18)), (1, FXColor.white.alpha(0.02))], pt(0, -2), 0, bl)
            ctx.beginPath(); Art.ellipse(ctx, 0, -2, bl * 0.96, 7); Art.stroke(ctx, FXColor.white.alpha(0.35), 1.2)
        }
        let ghosts: [(Double, Double)] = fast ? [(0, 0.8), (0.45, 0.35), (0.9, 0.2)] : [(0, 1)]
        for (da, al) in ghosts {
            let w = max(0.1, abs(cos(hang + da)))
            ctx.saveGState(); ctx.setAlpha(CGFloat(al * fade)); ctx.scaleBy(x: CGFloat(w), y: 1)
            Art.shape(ctx, [(0, FXColor(0xffc24d)), (0.5, FXColor(0xfff0b8)), (1, FXColor(0xe08a00))], pt(-bl, 0), pt(bl, 0), stroke: FXColor(0x8a5a10), lw: 1.5 / max(w, 0.3)) { Art.ellipse(ctx, 0, 0, bl, 4.6) }
            Art.flat(ctx, FXColor.white.alpha(0.55)) { Art.ellipse(ctx, -bl * 0.35, -1.6, bl * 0.38, 1.1) }
            ctx.restoreGState()
        }
        Art.shape(ctx, [(0, FXColor(0xff8a9a)), (1, FXColor(0xd93a54))], pt(0, -6), pt(0, 6), stroke: FXColor(0x7a1a30), lw: 1.6) { Art.circle(ctx, 0, 0, 6) }
        Art.flat(ctx, FXColor.white.alpha(0.8)) { Art.circle(ctx, -2, -2, 1.8) }
        ctx.restoreGState()
        ctx.restoreGState()
    }
}
