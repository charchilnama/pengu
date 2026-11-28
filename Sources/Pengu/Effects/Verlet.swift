import CoreGraphics
import Foundation

// Verlet simulations ported from the approved prototype (tools/brainlab/out/proto/fall-scenes-v3.html).
// Pure (no drawing dependencies except the draw methods, which take a CGContext). Units: prototype pixels, y down.

struct VNode { var x = 0.0, y = 0.0, px = 0.0, py = 0.0 }

/// Rope: chain of `n` points with a fixed segment length; optional pinned ends.
final class Rope {
    let n: Int
    var seg: Double
    var p: [VNode]
    init(_ n: Int, length: Double) { self.n = n; seg = length / Double(n - 1); p = Array(repeating: VNode(), count: n) }

    func place(_ a: CGPoint, _ b: CGPoint) {
        for i in 0..<n {
            let k = Double(i) / Double(n - 1)
            let x = Double(a.x) + Double(b.x - a.x) * k, y = Double(a.y) + Double(b.y - a.y) * k
            p[i] = VNode(x: x, y: y, px: x, py: y)
        }
    }

    func step(_ dt: Double, a: CGPoint?, b: CGPoint?, gravity g: Double = 700, damping d: Double = 0.985, wind w: Double = 0, floor: Double? = nil) {
        for i in 0..<n {
            let vx = (p[i].x - p[i].px) * d, vy = (p[i].y - p[i].py) * d
            p[i].px = p[i].x; p[i].py = p[i].y
            p[i].x += vx + w * dt * dt; p[i].y += vy + g * dt * dt
        }
        for _ in 0..<14 {
            if let a { p[0].x = Double(a.x); p[0].y = Double(a.y) }
            if let b { p[n - 1].x = Double(b.x); p[n - 1].y = Double(b.y) }
            for i in 0..<(n - 1) {
                let dx = p[i + 1].x - p[i].x, dy = p[i + 1].y - p[i].y
                let l = hypot(dx, dy)
                let L = l == 0 ? 1 : l
                let df = (L - seg) / L * 0.5
                let pa = i == 0 && a != nil, pb = i == n - 2 && b != nil
                if pa { p[i + 1].x -= dx * df * 2; p[i + 1].y -= dy * df * 2 }
                else if pb { p[i].x += dx * df * 2; p[i].y += dy * df * 2 }
                else { p[i].x += dx * df; p[i].y += dy * df; p[i + 1].x -= dx * df; p[i + 1].y -= dy * df }
            }
            if let floor { for i in 0..<n where p[i].y > floor { p[i].y = floor } }
        }
        if let a { p[0].x = Double(a.x); p[0].y = Double(a.y) }
        if let b { p[n - 1].x = Double(b.x); p[n - 1].y = Double(b.y) }
    }

    /// Total length of the polyline (for the length-constraint test).
    var polylineLength: Double { (0..<(n - 1)).reduce(0) { $0 + hypot(p[$1 + 1].x - p[$1].x, p[$1 + 1].y - p[$1].y) } }

    func draw(_ ctx: CGContext, width: Double = 2, color: FXColor = FXColor(0x3a2e48), alpha: Double = 1) {
        ctx.saveGState()
        ctx.setAlpha(CGFloat(alpha)); ctx.setStrokeColor(color.cg); ctx.setLineWidth(CGFloat(width))
        ctx.setLineCap(.round); ctx.setLineJoin(.round)
        ctx.beginPath(); ctx.move(to: CGPoint(x: p[0].x, y: p[0].y))
        if n > 2 {
            for i in 1..<(n - 1) {
                let m = CGPoint(x: (p[i].x + p[i + 1].x) / 2, y: (p[i].y + p[i + 1].y) / 2)
                ctx.addQuadCurve(to: m, control: CGPoint(x: p[i].x, y: p[i].y))
            }
        }
        ctx.addLine(to: CGPoint(x: p[n - 1].x, y: p[n - 1].y))
        ctx.strokePath(); ctx.restoreGState()
    }
}

struct CNode { var x = 0.0, y = 0.0, z = 0.0, px = 0.0, py = 0.0, pz = 0.0 }

/// Tapered 3D cloth (cape): verlet particles with depth, row 0 pinned, real surface normals for shading.
final class Cloth {
    let c: Int, r: Int
    var w0: Double, w1: Double, dy: Double, k = 1.0
    var p: [CNode]
    init(cols: Int, rows: Int, w0: Double, w1: Double, height: Double) {
        c = cols; r = rows; self.w0 = w0; self.w1 = w1; dy = height / Double(rows - 1)
        p = Array(repeating: CNode(), count: cols * rows)
    }
    func at(_ i: Int, _ j: Int) -> CNode { p[j * c + i] }
    func dxRow(_ j: Int) -> Double { k * (w0 + (w1 - w0) * Double(j) / Double(r - 1)) / Double(c - 1) }

    func initialise(pins: [CGPoint], rowStep: Double = 9) {
        for kk in 0..<p.count {
            let i = kk % c, j = kk / c
            let x = Double(pins[i].x), y = Double(pins[i].y) + Double(j) * rowStep
            p[kk] = CNode(x: x, y: y, z: 0, px: x, py: y, pz: 0)
        }
    }

    func step(_ dt: Double, pins: [CGPoint], wind: (Double, Double), gravity g: Double, turbulence tb: Double, time tm: Double, limits lim: (Double, Double, Double, Double)?) {
        for kk in 0..<p.count {
            let i = kk % c, j = kk / c, f = Double(j) / Double(r - 1)
            let di = Double(i), dj = Double(j)
            let vx = (p[kk].x - p[kk].px) * 0.975, vy = (p[kk].y - p[kk].py) * 0.975, vz = (p[kk].z - p[kk].pz) * 0.96
            p[kk].px = p[kk].x; p[kk].py = p[kk].y; p[kk].pz = p[kk].z
            let tx = (sin(tm * 7 - dj * 0.8 + di * 0.5) * 700 + sin(tm * 15 + di * 1.3 + dj * 0.9) * 300) * tb * f
            let ty = (sin(tm * 6.3 - dj * 0.9 - di * 0.6) * 1300 + sin(tm * 13 + di * 0.8 - dj * 1.2) * 400) * tb * f
            let tz = (sin(tm * 6.5 - dj * 0.9 + di * 0.6) * 1500 + sin(tm * 14 + di * 1.1 + dj * 0.7) * 500) * tb * f - 50 * p[kk].z
            p[kk].x += vx + (wind.0 + tx) * dt * dt
            p[kk].y += vy + (g + wind.1 + ty) * dt * dt
            p[kk].z += vz + tz * dt * dt
        }
        for _ in 0..<12 {
            for i in 0..<c { p[i].x = Double(pins[i].x); p[i].y = Double(pins[i].y); p[i].z = 0 }
            for j in 0..<r {
                for i in 0..<c {
                    if i < c - 1 { cons(j * c + i, j * c + i + 1, dxRow(j), 1) }
                    if j < r - 1 { cons(j * c + i, (j + 1) * c + i, dy * k, 1) }
                    if j < r - 1 && i < c - 1 {
                        let dl = hypot(dxRow(j), dy * k)
                        cons(j * c + i, (j + 1) * c + i + 1, dl, 0.4)
                        cons(j * c + i + 1, (j + 1) * c + i, dl, 0.4)
                    }
                }
            }
        }
        for i in 0..<c { p[i].x = Double(pins[i].x); p[i].y = Double(pins[i].y); p[i].z = 0 }
        if let lim {
            for kk in 0..<p.count {
                p[kk].x = FX.clamp(p[kk].x, lim.0, lim.2); p[kk].y = FX.clamp(p[kk].y, lim.1, lim.3); p[kk].z = FX.clamp(p[kk].z, -90, 90)
            }
        }
    }

    private func cons(_ a: Int, _ b: Int, _ L: Double, _ k: Double) {
        let dx = p[b].x - p[a].x, dy = p[b].y - p[a].y, dz = p[b].z - p[a].z
        let d0 = sqrt(dx * dx + dy * dy + dz * dz), d = d0 == 0 ? 1 : d0
        let f = (d - L) / d * 0.5 * k
        p[a].x += dx * f; p[a].y += dy * f; p[a].z += dz * f
        p[b].x -= dx * f; p[b].y -= dy * f; p[b].z -= dz * f
    }

    func draw(_ ctx: CGContext, color col: FXColor, sheen: Double = 1) {
        let L = [-0.45, -0.6, 0.66]
        let Ln = sqrt(L[0] * L[0] + L[1] * L[1] + L[2] * L[2])
        let Hv = [L[0] / Ln, L[1] / Ln, L[2] / Ln + 1]
        let Hn = sqrt(Hv[0] * Hv[0] + Hv[1] * Hv[1] + Hv[2] * Hv[2])
        let cw = c - 1, rh = r - 1
        var SH = [Double](), SP = [Double](), BK = [Bool]()
        for j in 0..<rh {
            for i in 0..<cw {
                let a = at(i, j), b = at(i + 1, j), d = at(i, j + 1), e = at(i + 1, j + 1)
                let ux = (b.x - a.x + e.x - d.x) / 2, uy = (b.y - a.y + e.y - d.y) / 2, uz = (b.z - a.z + e.z - d.z) / 2
                let vx = (d.x - a.x + e.x - b.x) / 2, vy = (d.y - a.y + e.y - b.y) / 2, vz = (d.z - a.z + e.z - b.z) / 2
                var nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx
                let nl0 = sqrt(nx * nx + ny * ny + nz * nz), nl = nl0 == 0 ? 1 : nl0
                nx /= nl; ny /= nl; nz /= nl
                let back = nz < 0
                if back { nx = -nx; ny = -ny; nz = -nz }
                let dot = FX.clamp(nx * L[0] / Ln + ny * L[1] / Ln + nz * L[2] / Ln)
                let hd = FX.clamp((nx * Hv[0] + ny * Hv[1] + nz * Hv[2]) / Hn)
                SH.append(0.3 + 0.7 * pow(dot, 0.8)); SP.append(pow(hd, 18)); BK.append(back)
            }
        }
        func bl(_ arr: [Double], _ i: Int, _ j: Int) -> Double {
            var s = 0.0, n = 0.0
            for dj in -1...1 { for di in -1...1 {
                let ii = i + di, jj = j + dj
                if ii < 0 || jj < 0 || ii >= cw || jj >= rh { continue }
                let w = (di != 0 || dj != 0) ? 1.0 : 1.2
                s += arr[jj * cw + ii] * w; n += w
            } }
            return s / n
        }
        ctx.saveGState()
        ctx.setLineJoin(.round); ctx.setLineCap(.round)
        for j in 0..<rh {
            for i in 0..<cw {
                let a = at(i, j), b = at(i + 1, j), d = at(i, j + 1), e = at(i + 1, j + 1)
                let k = j * cw + i, sh = bl(SH, i, j), sp = sheen * bl(SP, i, j) * 0.6
                let base = BK[k] ? col.mixed(FXColor(0x7a1040), 0.35) : col
                let fill = base.mixed(.black, 0.4).mixed(base.mixed(.white, 0.25), sh)
                ctx.setFillColor(fill.cg); ctx.setStrokeColor(fill.cg); ctx.setLineWidth(1.6)
                ctx.beginPath()
                ctx.move(to: CGPoint(x: a.x, y: a.y)); ctx.addLine(to: CGPoint(x: b.x, y: b.y))
                ctx.addLine(to: CGPoint(x: e.x, y: e.y)); ctx.addLine(to: CGPoint(x: d.x, y: d.y)); ctx.closePath()
                ctx.drawPath(using: .fillStroke)
                if sp > 0.03 {
                    ctx.setFillColor(CGColor(srgbRed: 1, green: 0.925, blue: 0.925, alpha: CGFloat(min(0.7, sp))))
                    ctx.beginPath()
                    ctx.move(to: CGPoint(x: a.x, y: a.y)); ctx.addLine(to: CGPoint(x: b.x, y: b.y))
                    ctx.addLine(to: CGPoint(x: e.x, y: e.y)); ctx.addLine(to: CGPoint(x: d.x, y: d.y)); ctx.closePath()
                    ctx.fillPath()
                }
            }
        }
        ctx.setStrokeColor(col.mixed(.black, 0.55).cg); ctx.setLineWidth(2)
        for side in [0, c - 1] {
            ctx.beginPath()
            for j in 0..<r { let q = at(side, j); j == 0 ? ctx.move(to: CGPoint(x: q.x, y: q.y)) : ctx.addLine(to: CGPoint(x: q.x, y: q.y)) }
            ctx.strokePath()
        }
        // gold hem
        ctx.beginPath()
        for i in 0..<c { let q = at(i, r - 1); i == 0 ? ctx.move(to: CGPoint(x: q.x, y: q.y)) : ctx.addLine(to: CGPoint(x: q.x, y: q.y)) }
        ctx.setStrokeColor(FXColor(0xa87a10).cg); ctx.setLineWidth(5); ctx.strokePath()
        ctx.beginPath()
        for i in 0..<c { let q = at(i, r - 1); i == 0 ? ctx.move(to: CGPoint(x: q.x, y: q.y)) : ctx.addLine(to: CGPoint(x: q.x, y: q.y)) }
        ctx.setStrokeColor(FXColor(0xffd75a).cg); ctx.setLineWidth(3); ctx.strokePath()
        ctx.restoreGState()
    }
}
