import CoreGraphics
import Foundation

/// Deformable parachute canopy: 9 skirt points + apex, verlet with a spring back to the intended shape.
final class Canopy {
    var s = Array(repeating: VNode(), count: 9)
    var a = VNode()
    var inited = false
    var asym = 0.0

    func step(_ dt: Double, t: Double, center C: (Double, Double), rot: Double, width wd: Double, height hc: Double, asym target: Double,
              flutter fl: Double, stiffness ks: Double, gravity grav: Double, floor: Double?) {
        let cs = cos(rot), sn = sin(rot)
        func to(_ x: Double, _ y: Double) -> (Double, Double) { (C.0 + x * cs - y * sn, C.1 + x * sn + y * cs) }
        asym += (target - asym) * 0.12
        let rest: [(Double, Double)] = (0..<9).map { i in
            let u = Double(i) / 4 - 1, au = abs(u), sc = 1 + (u < 0 ? 1 : -1) * asym * 0.13
            let di = Double(i)
            return to(wd * u * sc + fl * 0.35 * sin(t * (13 + di) + di) * pow(au, 1.5), 5 * (1 - u * u) - fl * sin(t * (17 + di * 1.9) + di * 2.3) * pow(au, 1.4))
        }
        let ra = to(0, -hc + fl * 0.25 * sin(t * 9))
        let rs = rest + [ra]
        if !inited {
            for i in 0..<9 { s[i] = VNode(x: rs[i].0, y: rs[i].1, px: rs[i].0, py: rs[i].1) }
            a = VNode(x: rs[9].0, y: rs[9].1, px: rs[9].0, py: rs[9].1)
            inited = true
        }
        func integrate(_ q: inout VNode, _ i: Int) {
            let k = i == 9 ? ks * 0.7 : ks
            let vx = (q.x - q.px) * 0.9, vy = (q.y - q.py) * 0.9
            q.px = q.x; q.py = q.y
            q.x += vx + k * (rs[i].0 - q.x) * dt * dt
            q.y += vy + (k * (rs[i].1 - q.y) + grav) * dt * dt
            if let floor, q.y > floor { q.y = floor; q.py = q.y }
        }
        for i in 0..<9 { integrate(&s[i], i) }
        integrate(&a, 9)
        for i in 1..<8 {
            let p0 = s[i - 1], p1 = s[i + 1]
            s[i].y += 0.1 * ((p0.y + p1.y) / 2 - s[i].y)
            s[i].x += 0.1 * ((p0.x + p1.x) / 2 - s[i].x)
        }
    }

    func axis() -> (Double, Double) {
        let mx = (s[0].x + s[8].x) / 2, my = (s[0].y + s[8].y) / 2
        let ux = a.x - mx, uy = a.y - my
        let ul = hypot(ux, uy), l = ul == 0 ? 1 : ul
        return (ux / l, uy / l)
    }

    private func merid(_ i: Int) -> [(Double, Double)] {
        let S0 = s[i], (ux, uy) = axis(), sx = -uy, sy = ux
        let dxs = (S0.x - a.x) * sx + (S0.y - a.y) * sy
        let h = (a.x - S0.x) * ux + (a.y - S0.y) * uy
        return [(a.x + sx * dxs * 0.6, a.y + sy * dxs * 0.6), (S0.x + ux * h * 0.55 + sx * dxs * 0.1, S0.y + uy * h * 0.55 + sy * dxs * 0.1), (S0.x, S0.y)]
    }

    /// Adds panel i's outline to the current path (does not begin it).
    private func pan(_ ctx: CGContext, _ i: Int) {
        let m0 = merid(i), m1 = merid(i + 1), S1 = s[i + 1]
        let mx = (s[i].x + S1.x) / 2, my = (s[i].y + S1.y) / 2, (ux, uy) = axis()
        func P(_ p: (Double, Double)) -> CGPoint { CGPoint(x: p.0, y: p.1) }
        ctx.move(to: CGPoint(x: a.x, y: a.y))
        ctx.addCurve(to: P(m0[2]), control1: P(m0[0]), control2: P(m0[1]))
        ctx.addQuadCurve(to: CGPoint(x: S1.x, y: S1.y), control: CGPoint(x: mx + ux * 7, y: my + uy * 7))
        ctx.addCurve(to: CGPoint(x: a.x, y: a.y), control1: P(m1[1]), control2: P(m1[0]))
        ctx.closePath()
    }

    func draw(_ ctx: CGContext, colors cols: [FXColor], alpha: Double = 1, highlight hl: Double = 1) {
        let wd = max(1, hypot(s[8].x - s[0].x, s[8].y - s[0].y))
        ctx.saveGState(); ctx.setAlpha(CGFloat(alpha)); ctx.setLineJoin(.round)
        ctx.beginPath(); for i in 0..<8 { pan(ctx, i) }
        Art.shadow(ctx, alpha: 0.3, blur: 10, dy: 6); ctx.setFillColor(FXColor(0xcccccc).cg); ctx.fillPath(); Art.noShadow(ctx)
        for i in 0..<8 {
            let u = (Double(i) + 0.5) / 4 - 1, c = cols[i % cols.count], s0 = s[i], s1 = s[i + 1]
            let lit = FX.clamp(0.55 - 0.28 * u * u - 0.12 * u)
            ctx.beginPath(); pan(ctx, i)
            Art.fillLinear(ctx, [(0, c.mixed(.black, 0.3).mixed(c.mixed(.white, 0.12), lit)), (0.45, c.mixed(.black, 0.1).mixed(c.mixed(.white, 0.3), lit)), (1, c.mixed(.black, 0.38).mixed(c.mixed(.white, 0.04), lit))],
                           CGPoint(x: s0.x, y: s0.y), CGPoint(x: s1.x, y: s1.y))
            ctx.beginPath(); pan(ctx, i); Art.stroke(ctx, FXColor(0x281432, a: 0.35), 1.3)
        }
        ctx.saveGState()
        ctx.beginPath(); for i in 0..<8 { pan(ctx, i) }; ctx.clip()
        let my = (s[0].y + s[8].y) / 2, mxx = (s[0].x + s[8].x) / 2
        ctx.beginPath(); ctx.addRect(CGRect(x: mxx - wd, y: a.y - 6, width: 2 * wd, height: my - a.y + 16))
        Art.fillLinear(ctx, [(0, FXColor.white.alpha(0.38)), (0.45, FXColor.white.alpha(0)), (1, FXColor(0x000032, a: 0.34))], CGPoint(x: 0, y: a.y), CGPoint(x: 0, y: my + 8))
        ctx.beginPath(); ctx.addRect(CGRect(x: mxx - wd, y: a.y - 6, width: 2 * wd, height: my - a.y + 16))
        Art.fillRadial(ctx, [(0, FXColor.white.alpha(0.55 * hl)), (1, FXColor.white.alpha(0))], CGPoint(x: mxx - wd * 0.28, y: a.y + (my - a.y) * 0.32), 0, wd * 0.34)
        ctx.restoreGState()
        ctx.beginPath(); for i in 0..<8 { pan(ctx, i) }; Art.stroke(ctx, cols[0].mixed(.black, 0.6), 2)
        ctx.restoreGState()
    }
}
