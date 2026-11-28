import Foundation
import simd

// MeshKit: tiny procedural geometry kit for the 3D outfit items (no Metal, no AppKit: pure and testable).
// Everything is built in the penguin's REST-WORLD space (x = penguin's left, y up, z = front), the same space the GLB
// body mesh lives in. Normals come from the parametrisation (central differences), UVs are the parameters.

/// One vertex. `color.a` = opacity, `color2.w` = skin weight (0 = follows the body node, 1 = follows the head node; the
/// shader blends like the fur body does in the neck range). `params` = (material, aux/glow flag, pattern, pattern count).
struct OVertex {
    var pos: SIMD3<Float>
    var normal: SIMD3<Float>
    var uv: SIMD2<Float>
    var color: SIMD4<Float>
    var color2: SIMD4<Float>
    var params: SIMD4<Float>
}

/// Surface look, stamped onto every vertex of a mesh.
struct OStyle {
    enum Mat: Float { case fabric = 0, satin = 1, plastic = 2, metal = 3, glass = 4, emissive = 5, fuzz = 6, canvas = 7 }
    enum Pattern: Float { case none = 0, ribs = 1, stripes = 2, party = 3, dots = 4, weave = 5, knit = 6 }
    var mat: Mat = .fabric
    var c1: SIMD4<Float> = SIMD4(1, 1, 1, 1)      // linear rgb, alpha
    var c2: SIMD4<Float> = SIMD4(1, 1, 1, 1)
    var pattern: Pattern = .none
    var count: Float = 0
    var glow: Float = 0

    init(_ mat: Mat, _ hex: UInt32, alpha: Float = 1, hex2: UInt32? = nil, pattern: Pattern = .none, count: Float = 0, glow: Float = 0) {
        self.mat = mat
        c1 = linearHex(hex); c1.w = alpha
        c2 = linearHex(hex2 ?? hex); c2.w = 1
        self.pattern = pattern; self.count = count; self.glow = glow
    }
}

struct OMesh {
    var v: [OVertex] = []
    var idx: [UInt32] = []

    var isEmpty: Bool { v.isEmpty }
    var triangleCount: Int { idx.count / 3 }

    mutating func append(_ o: OMesh) {
        let base = UInt32(v.count)
        v += o.v
        idx += o.idx.map { $0 + base }
    }

    /// Applies a rigid / uniform-scale / affine transform to positions (and normals by the inverse transpose).
    func transformed(_ m: float4x4) -> OMesh {
        var o = self
        let nm = m.inverse.transpose
        for i in o.v.indices {
            let p = m * SIMD4(o.v[i].pos, 1)
            o.v[i].pos = SIMD3(p.x, p.y, p.z)
            let n = nm * SIMD4(o.v[i].normal, 0)
            let nn = SIMD3(n.x, n.y, n.z)
            o.v[i].normal = simd_length(nn) > 1e-8 ? simd_normalize(nn) : o.v[i].normal
        }
        return o
    }

    func styled(_ s: OStyle) -> OMesh {
        var o = self
        for i in o.v.indices {
            o.v[i].color = s.c1
            o.v[i].color2 = SIMD4(s.c2.x, s.c2.y, s.c2.z, o.v[i].color2.w)
            o.v[i].params = SIMD4(s.mat.rawValue, s.glow, s.pattern.rawValue, s.count)
        }
        return o
    }

    /// Skin weight: 0 body, 1 head, nil = the fur body's own neck blend (smoothstep over y 1.2...1.5).
    func skinned(_ w: Float?) -> OMesh {
        var o = self
        for i in o.v.indices {
            let y = o.v[i].pos.y
            let k = w ?? { let t = min(1, max(0, (y - 1.2) / 0.3)); return t * t * (3 - 2 * t) }()
            o.v[i].color2.w = k
        }
        return o
    }

    var bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        for x in v { lo = pointwiseMin(lo, x.pos); hi = pointwiseMax(hi, x.pos) }
        return (lo, hi)
    }

    /// Flat floats in the GPU layout (20 per vertex: pos3 normal3 uv2 color4 color2 4 params4).
    var gpuFloats: [Float] {
        var f = [Float](); f.reserveCapacity(v.count * 20)
        for x in v {
            f += [x.pos.x, x.pos.y, x.pos.z, x.normal.x, x.normal.y, x.normal.z, x.uv.x, x.uv.y]
            f += [x.color.x, x.color.y, x.color.z, x.color.w, x.color2.x, x.color2.y, x.color2.z, x.color2.w]
            f += [x.params.x, x.params.y, x.params.z, x.params.w]
        }
        return f
    }
    static let floatsPerVertex = 20
}

// MARK: splines

/// Catmull-Rom through `pts` evaluated at t in 0...1 (open) or periodic (closed).
func catmull<T: SIMD>(_ pts: [T], _ t: Float, closed: Bool = false) -> T where T.Scalar == Float {
    let n = pts.count
    if n == 1 { return pts[0] }
    let segs = closed ? n : n - 1
    let s = (closed ? t - floor(t) : min(max(t, 0), 1)) * Float(segs)
    let i = min(Int(s), segs - 1), f = s - Float(i)
    func P(_ k: Int) -> T {
        if closed { return pts[((k % n) + n) % n] }
        if k < 0 { return pts[0] + (pts[0] - pts[1]) }
        if k >= n { return pts[n - 1] + (pts[n - 1] - pts[n - 2]) }
        return pts[k]
    }
    let p0 = P(i - 1), p1 = P(i), p2 = P(i + 1), p3 = P(i + 2)
    let f2 = f * f, f3 = f2 * f
    let a = p1 * 2
    let b = (p2 - p0) * f
    let c = (p0 * 2 - p1 * 5 + p2 * 4 - p3) * f2
    let d = (p1 * 3 - p0 - p2 * 3 + p3) * f3
    return (a + b + c + d) * 0.5
}

// MARK: surfaces

enum MeshKit {
    /// A parametric surface on a (nu x nv) grid; u in 0...1 (wraps when `wrapU`), v in 0...1. Normals = cross(dP/du, dP/dv),
    /// triangle winding agrees with them (counter-clockwise seen from the normal side); `flip` reverses both.
    static func surface(nu: Int, nv: Int, flip: Bool = false, uvScale: SIMD2<Float> = SIMD2(1, 1), _ f: (Float, Float) -> SIMD3<Float>) -> OMesh {
        var m = OMesh()
        let e: Float = 1e-3
        for j in 0...nv {
            let v = Float(j) / Float(nv)
            for i in 0...nu {
                let u = Float(i) / Float(nu)
                let p = f(u, v)
                // derivatives away from the poles / seams
                let vc = min(max(v, 0.004), 0.996)
                let du = f(u + e, vc) - f(u - e, vc)
                let dv = f(u, min(1, vc + e)) - f(u, max(0, vc - e))
                var n = simd_cross(du, dv)
                let len = simd_length(n)
                n = len > 1e-12 ? n / len : SIMD3(0, 1, 0)
                if flip { n = -n }
                m.v.append(OVertex(pos: p, normal: n, uv: SIMD2(u * uvScale.x, v * uvScale.y), color: SIMD4(1, 1, 1, 1), color2: SIMD4(1, 1, 1, 0), params: .zero))
            }
        }
        let row = nu + 1
        for j in 0..<nv {
            for i in 0..<nu {
                let a = UInt32(j * row + i), b = a + 1, c = a + UInt32(row) + 1, d = a + UInt32(row)
                if flip { m.idx += [a, c, b, a, d, c] } else { m.idx += [a, b, c, a, c, d] }
            }
        }
        return m
    }

    /// Flips the mesh if its normals mostly point toward `centre` (so closed solids end up outward).
    static func outward(_ m: OMesh, from centre: SIMD3<Float>) -> OMesh {
        var s: Float = 0
        for x in m.v { s += simd_dot(x.normal, x.pos - centre) }
        guard s < 0 else { return m }
        var o = m
        for i in o.v.indices { o.v[i].normal = -o.v[i].normal }
        for t in stride(from: 0, to: o.idx.count, by: 3) { o.idx.swapAt(t + 1, t + 2) }
        return o
    }

    /// Elliptical rings stacked along y, smooth between them. Each ring: (y, rx, rz, cz) plus a radius ripple (ribs).
    /// u runs around from the front (+z) toward +x; v bottom -> top.
    struct Ring { var y: Float; var rx: Float; var rz: Float; var cz: Float; var cx: Float = 0 }
    static func lathe(_ rings: [Ring], segs: Int = 48, steps: Int? = nil, ripple: (n: Float, amp: Float)? = nil, flip: Bool = false, uvScale: SIMD2<Float> = SIMD2(1, 1)) -> OMesh {
        let pts = rings.map { SIMD4<Float>($0.y, $0.rx, $0.rz, $0.cz) }
        let cxs = rings.map { SIMD4<Float>($0.cx, 0, 0, 0) }
        let nv = steps ?? max(8, rings.count * 4)
        let m = surface(nu: segs, nv: nv, flip: flip, uvScale: uvScale) { u, v in
            let r = catmull(pts, v), cx = catmull(cxs, v).x
            let a = u * 2 * .pi
            let rip = ripple.map { 1 + $0.amp * cos($0.n * a) } ?? 1
            return SIMD3(cx + r.y * rip * sin(a), r.x, r.w + r.z * rip * cos(a))
        }
        return m
    }

    /// Ellipsoid / sphere.
    static func ellipsoid(centre c: SIMD3<Float>, radii r: SIMD3<Float>, segs: Int = 24, rings: Int = 14, bump: ((SIMD3<Float>) -> Float)? = nil) -> OMesh {
        surface(nu: segs, nv: rings, flip: true) { u, v in
            let a = u * 2 * .pi, b = v * .pi
            let d = SIMD3(sin(b) * sin(a), cos(b), sin(b) * cos(a))
            let k = bump?(d) ?? 1
            return c + SIMD3(d.x * r.x, d.y * r.y, d.z * r.z) * k
        }
    }

    /// Superellipsoid (rounded box for exponent ~0.3, 1 = ellipsoid).
    static func superellipsoid(centre c: SIMD3<Float>, half h: SIMD3<Float>, exponent e: Float, segs: Int = 40, rings: Int = 28) -> OMesh {
        func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
        return surface(nu: segs, nv: rings) { u, v in
            let a = u * 2 * .pi, b = (v - 0.5) * .pi   // b: -pi/2 ... pi/2 (south -> north pole)
            return c + SIMD3(h.x * sp(cos(b)) * sp(sin(a)), h.y * sp(sin(b)), h.z * sp(cos(b)) * sp(cos(a)))
        }
    }

    /// Sweep of an (optionally elliptical) cross-section along a Catmull-Rom path. `radius(t)` = (across, along-up) half sizes.
    /// The frame uses `up` as reference so closed loops and flat ribbons keep their orientation.
    static func tube(_ path: [SIMD3<Float>], closed: Bool = false, segs: Int = 12, steps: Int? = nil, up: SIMD3<Float> = SIMD3(0, 1, 0),
                     upFn: ((SIMD3<Float>) -> SIMD3<Float>)? = nil,
                     radius: (Float) -> SIMD2<Float>, caps: Bool = true, uvScale: SIMD2<Float> = SIMD2(1, 1)) -> OMesh {
        let n = steps ?? max(12, path.count * 6)
        func frame(_ t: Float) -> (p: SIMD3<Float>, side: SIMD3<Float>, nrm: SIMD3<Float>) {
            let p = catmull(path, t, closed: closed)
            let e: Float = 1e-3
            var tan = catmull(path, closed ? t + e : min(1, t + e), closed: closed) - catmull(path, closed ? t - e : max(0, t - e), closed: closed)
            tan = simd_length(tan) > 1e-9 ? simd_normalize(tan) : SIMD3(0, 0, 1)
            var ref = upFn?(p) ?? up
            if abs(simd_dot(ref, tan)) > 0.97 { ref = SIMD3(1, 0, 0) }
            let nrm = simd_normalize(ref - tan * simd_dot(ref, tan))     // "up" in the section plane
            let side = simd_cross(tan, nrm)
            return (p, side, nrm)
        }
        var m = surface(nu: segs, nv: n, uvScale: uvScale) { u, v in
            let f = frame(v), r = radius(v), a = u * 2 * .pi
            return f.p + f.side * (cos(a) * r.x) + f.nrm * (sin(a) * r.y)
        }
        // surface() orients by (dP/du x dP/dv); make it outward by testing against the path centre line
        var s: Float = 0
        for k in stride(from: 0, to: m.v.count, by: 7) {
            let v = Float(k / (segs + 1)) / Float(n)
            s += simd_dot(m.v[k].normal, m.v[k].pos - frame(v).p)
        }
        if s < 0 { m = surface(nu: segs, nv: n, flip: true, uvScale: uvScale) { u, v in
            let f = frame(v), r = radius(v), a = u * 2 * .pi
            return f.p + f.side * (cos(a) * r.x) + f.nrm * (sin(a) * r.y)
        } }
        if caps && !closed {
            for end in [0, 1] as [Float] {
                let f = frame(end), r = radius(end)
                var c = surface(nu: segs, nv: 1) { u, v in
                    let a = u * 2 * .pi
                    return f.p + (f.side * (cos(a) * r.x) + f.nrm * (sin(a) * r.y)) * v
                }
                c = outwardCap(c, normal: end == 0 ? -simd_cross(f.side, f.nrm) : simd_cross(f.side, f.nrm))
                m.append(c)
            }
        }
        return m
    }

    /// Forces a flat cap to face `normal` (normals + winding).
    private static func outwardCap(_ m: OMesh, normal: SIMD3<Float>) -> OMesh {
        var o = m
        for i in o.v.indices { o.v[i].normal = normal }
        // winding: make geometric normal agree
        for t in stride(from: 0, to: o.idx.count, by: 3) {
            let a = o.v[Int(o.idx[t])].pos, b = o.v[Int(o.idx[t + 1])].pos, c = o.v[Int(o.idx[t + 2])].pos
            if simd_dot(simd_cross(b - a, c - a), normal) < 0 { o.idx.swapAt(t + 1, t + 2) }
        }
        return o
    }

    /// Flat annulus / disc facing +y at height y (inner radius 0 = disc), elliptical (rx, rz) around (cx, cz).
    static func disc(y: Float, inner: Float = 0, rx: Float, rz: Float, cx: Float = 0, cz: Float = 0, segs: Int = 48, down: Bool = false) -> OMesh {
        let m = surface(nu: segs, nv: 1) { u, v in
            let a = u * 2 * .pi, k = inner + (1 - inner) * v
            return SIMD3(cx + rx * k * sin(a), y, cz + rz * k * cos(a))
        }
        return outwardCap(m, normal: SIMD3(0, down ? -1 : 1, 0))
    }

    /// Rotation about an axis through a pivot.
    static func rotate(_ angle: Float, axis: SIMD3<Float>, about pivot: SIMD3<Float> = .zero) -> float4x4 {
        translation(pivot) * float4x4(simd_quatf(angle: angle, axis: simd_normalize(axis))) * translation(-pivot)
    }
}

/// Cheap deterministic hash noise in -1...1 (for the pom-pom fuzz).
func hashNoise(_ a: Float, _ b: Float) -> Float {
    let s = sin(a * 127.1 + b * 311.7) * 43758.5453
    return (s - floor(s)) * 2 - 1
}
