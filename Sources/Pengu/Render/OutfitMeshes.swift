import Foundation
import simd

// OutfitMeshes: the 10 wardrobe items as real 3D meshes in the penguin's rest-world space (see MeshKit, BodyTable).
// Pure geometry: no Metal. The renderer (OutfitRenderer) uploads each item once into static buffers and only changes
// matrices per frame. Look = the approved vector items (tools/brainlab/out/proto/outfits/items.png), same palette.

/// Secondary-motion group a part belongs to (the renderer rotates the part about `pivot`).
enum OSway: UInt8 { case none, pom, tailA, tailB, streamer, tie }
enum OPass { case opaque, glass }

struct OPart {
    var mesh: OMesh
    var pass: OPass = .opaque
    var sway: OSway = .none
    var pivot = SIMD3<Float>.zero
}

struct OutfitModel {
    var id: String
    var parts: [OPart]
    /// Fade-scale anchor (rest-world): the item shrinks toward it while it fades out.
    var anchor: SIMD3<Float>
    var triangleCount: Int { parts.reduce(0) { $0 + $1.mesh.triangleCount } }
    var vertexCount: Int { parts.reduce(0) { $0 + $1.mesh.v.count } }
    var bounds: (lo: SIMD3<Float>, hi: SIMD3<Float>) {
        var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
        for p in parts where !p.mesh.isEmpty { let b = p.mesh.bounds; lo = pointwiseMin(lo, b.lo); hi = pointwiseMax(hi, b.hi) }
        return (lo, hi)
    }
}

// MARK: body fit

/// Lookups on the measured plush surface (BodyTable): where the head, neck and belly are, in rest-world space.
enum Fit {
    private static func rowPos(_ y: Float) -> (Int, Int, Float) {
        let t = min(max((y - 0.05) / 0.1, 0), 28)
        let k = Int(t)
        return (k, min(k + 1, 29), t - Float(k))
    }
    /// One row sampled at lateral |x| (bilinear, cells outside the body replaced by the last valid cell).
    private static func sample(_ table: [[Float]], _ k: Int, _ x: Float) -> Float? {
        let row = table[k]
        guard row[0] > -8 else { return nil }
        let t = min(max(abs(x) / 0.1, 0), 11)
        let j = Int(t), f = t - Float(j)
        func at(_ c: Int) -> Float { var c = min(c, 11); while c > 0 && row[c] < -8 { c -= 1 }; return row[c] }
        return at(j) * (1 - f) + at(j + 1) * f
    }
    private static func lookup(_ table: [[Float]], _ x: Float, _ y: Float) -> Float {
        let (k0, k1, f) = rowPos(y)
        let a = sample(table, k0, x) ?? sample(table, max(0, k0 - 1), x) ?? 0
        let b = sample(table, k1, x) ?? a
        return a * (1 - f) + b * f
    }
    static func front(_ x: Float, _ y: Float) -> Float { lookup(BodyTable.front, x, y) }
    static func back(_ x: Float, _ y: Float) -> Float { lookup(BodyTable.back, x, y) }
    static func halfWidth(_ y: Float) -> Float {
        let (k0, k1, f) = rowPos(y)
        let a = BodyTable.halfWidth[k0], b = BodyTable.halfWidth[k1]
        return a * (1 - f) + b * f
    }
    /// Elliptical cross-section of the body at height y, grown by `pad` (fur + fabric).
    static func ring(_ y: Float, pad: Float) -> MeshKit.Ring {
        let zf = front(0, y) + pad, zb = back(0, y) - pad
        return MeshKit.Ring(y: y, rx: halfWidth(y) + pad, rz: (zf - zb) / 2, cz: (zf + zb) / 2)
    }
    /// A closed loop around the body at height y.
    static func loop(_ y: Float, pad: Float, n: Int = 40, yOffset: ((Float) -> Float)? = nil) -> [SIMD3<Float>] {
        let r = ring(y, pad: pad)
        return (0..<n).map { i in
            let a = Float(i) / Float(n) * 2 * .pi
            return SIMD3(r.rx * sin(a), y + (yOffset?(a) ?? 0), r.cz + r.rz * cos(a))
        }
    }
    /// Radial reference for flat bands lying on the body (their thin side faces outward).
    static func outwardRef(_ p: SIMD3<Float>) -> SIMD3<Float> {
        simd_normalize(SIMD3(p.x, max(0, p.y - 1.0) * 1.5, p.z - 0.05) + SIMD3(0, 0, 1e-4))
    }
    static let headCentre = SIMD3<Float>(0, 2.0, 0.08)
}

// MARK: builders

enum OutfitMeshes {
    static let ids = ["beanie", "partyhat", "tophat", "headphones", "sunglasses", "roundglasses", "scarf", "bowtie", "backpack", "hairbow"]

    static func build(_ id: String) -> OutfitModel? {
        switch id {
        case "beanie": return beanie()
        case "partyhat": return partyHat()
        case "tophat": return topHat()
        case "headphones": return headphones()
        case "sunglasses": return sunglasses()
        case "roundglasses": return roundGlasses()
        case "scarf": return scarf()
        case "bowtie": return bowTie()
        case "backpack": return backpack()
        case "hairbow": return hairBow()
        default: return nil
        }
    }

    // helpers ---------------------------------------------------------------------------------------------------------
    private typealias S = OStyle
    private static func head(_ m: OMesh, _ s: OStyle) -> OMesh { m.styled(s).skinned(1) }
    private static func neck(_ m: OMesh, _ s: OStyle) -> OMesh { m.styled(s).skinned(nil) }
    private static func bodyOnly(_ m: OMesh, _ s: OStyle) -> OMesh { m.styled(s).skinned(0) }

    /// Merges meshes into one opaque part (or glass part).
    private static func part(_ ms: [OMesh], pass: OPass = .opaque, sway: OSway = .none, pivot: SIMD3<Float> = .zero) -> OPart {
        var m = OMesh(); for x in ms { m.append(x) }
        return OPart(mesh: m, pass: pass, sway: sway, pivot: pivot)
    }

    /// Ring dome that follows the head from `y0` up to the crown and closes over it.
    private static func dome(from y0: Float, to y1: Float, pad: (Float) -> Float, apex: Float, steps: Int = 7) -> [MeshKit.Ring] {
        var rings = (0...steps).map { i -> MeshKit.Ring in let y = y0 + (y1 - y0) * Float(i) / Float(steps); return Fit.ring(y, pad: pad(y)) }
        let top = rings.last!
        for k in 1...5 {
            let a = Float(k) / 5 * .pi / 2
            rings.append(MeshKit.Ring(y: top.y + (apex - top.y) * sin(a), rx: max(1e-4, top.rx * cos(a)), rz: max(1e-4, top.rz * cos(a)), cz: top.cz))
        }
        return rings
    }

    private static func smoothBump(_ d: SIMD3<Float>, _ amp: Float) -> Float {
        1 + amp * sin(13 * d.x + 4) * sin(11 * d.y + 1) * sin(17 * d.z + 2)
    }

    // 1. beanie -------------------------------------------------------------------------------------------------------
    static func beanie() -> OutfitModel {
        let red: UInt32 = 0xB3363A, cream: UInt32 = 0xF1E2C4
        let apexY: Float = 3.2
        let domeRings = dome(from: 2.36, to: 2.80, pad: { 0.065 + 0.11 * ($0 - 2.36) / 0.44 }, apex: apexY)
        let domeMesh = MeshKit.lathe(domeRings, segs: 48, steps: 28)
        // cuff: rolled band, thicker than the dome, rounded edges tucked toward the fur
        let cuffY: [Float] = [2.085, 2.11, 2.15, 2.24, 2.33, 2.375, 2.395]
        let cuffPad: [Float] = [0.04, 0.085, 0.108, 0.118, 0.108, 0.088, 0.066]
        let cuffRings = zip(cuffY, cuffPad).map { Fit.ring($0, pad: $1) }
        let cuff = MeshKit.lathe(cuffRings, segs: 48, steps: 16)
        let stripe = MeshKit.tube(Fit.loop(2.19, pad: 0.124, n: 36), closed: true, segs: 6, steps: 72, radius: { _ in SIMD2(0.016, 0.016) })
        let pomC = SIMD3<Float>(0, apexY + 0.08, Fit.ring(2.8, pad: 0).cz)
        let pom = MeshKit.ellipsoid(centre: pomC, radii: SIMD3(repeating: 0.2), segs: 22, rings: 14, bump: { smoothBump($0, 0.07) })
        let tilt = MeshKit.rotate(-0.07, axis: SIMD3(1, 0, 0), about: SIMD3(0, 2.1, 0.05))
        let fab = S(.fabric, red, pattern: .ribs, count: 28)
        let body = part([head(domeMesh, fab), head(cuff, fab), head(stripe, S(.fabric, cream, pattern: .knit, count: 1))].map { $0.transformed(tilt) })
        let pomP = part([head(pom, S(.fuzz, cream))].map { $0.transformed(tilt) }, sway: .pom, pivot: SIMD3(0, apexY, pomC.z))
        return OutfitModel(id: "beanie", parts: [body, pomP], anchor: Fit.headCentre)
    }

    // 2. party hat ----------------------------------------------------------------------------------------------------
    static func partyHat() -> OutfitModel {
        let h: Float = 1.3, r0: Float = 0.52
        let rings = (0...12).map { i -> MeshKit.Ring in
            let t = Float(i) / 12
            return MeshKit.Ring(y: h * t, rx: r0 * pow(1 - t, 0.92) + 1e-4, rz: r0 * pow(1 - t, 0.92) * 0.97 + 1e-4, cz: 0)
        }
        let place = translation(SIMD3(0.02, 2.6, 0.04)) * MeshKit.rotate(0, axis: SIMD3(0, 0, 1)) * float4x4(simd_quatf(angle: -0.24, axis: SIMD3(0, 0, 1))) * float4x4(simd_quatf(angle: 0.10, axis: SIMD3(1, 0, 0)))
        let cone = MeshKit.lathe(rings, segs: 40, steps: 18)
        let base = MeshKit.tube((0..<28).map { i in let a = Float(i) / 28 * 2 * .pi; return SIMD3(r0 * sin(a), 0.0, r0 * 0.97 * cos(a)) }, closed: true, segs: 6, steps: 56, radius: { _ in SIMD2(0.026, 0.026) })
        let under = MeshKit.disc(y: 0.0, rx: r0, rz: r0 * 0.97, segs: 32, down: true)
        let apex = SIMD3<Float>(0, h + 0.02, 0)
        let ball = MeshKit.ellipsoid(centre: apex, radii: SIMD3(repeating: 0.09), segs: 16, rings: 10)
        func streamer(_ dx: Float, _ dz: Float, _ len: Float) -> OMesh {
            let pts = (0...4).map { i -> SIMD3<Float> in let t = Float(i) / 4; return apex + SIMD3(dx * t + 0.04 * sin(t * 5), -len * t, dz * t) }
            return MeshKit.tube(pts, segs: 6, up: SIMD3(0, 0, 1), radius: { _ in SIMD2(0.03, 0.008) })
        }
        // elastic strap: a soft flat ribbon hugging the fur from the hat rim down the cheeks and under the chin
        func side(_ s: Float) -> [SIMD3<Float>] {
            ([2.40, 2.12, 1.84, 1.60] as [Float]).map { y in let r = Fit.ring(y, pad: 0.03); return SIMD3(s * r.rx * 0.97, y, r.cz - 0.02) }
        }
        func chin(_ x: Float, _ y: Float) -> SIMD3<Float> { SIMD3(x, y, Fit.front(x, y) + 0.03) }
        let strapPts = [SIMD3<Float>(-0.40, 2.62, 0.05)] + side(-1) + [chin(-0.66, 1.43), chin(-0.33, 1.38), chin(0, 1.36), chin(0.33, 1.38), chin(0.66, 1.43)] + side(1).reversed() + [SIMD3<Float>(0.50, 2.58, 0.05)]
        let strap = MeshKit.tube(strapPts, segs: 6, steps: 70, upFn: { p in simd_normalize(SIMD3(p.x, 0.0, p.z - 0.05) + SIMD3(0, 0.35, 0)) }, radius: { _ in SIMD2(0.06, 0.02) })
        let hatParts = [head(cone, S(.fabric, 0xE9739B, hex2: 0xFBEFD9, pattern: .party, count: 9)), head(under, S(.fabric, 0xFBEFD9)),
                        head(base, S(.metal, 0xF2C14E))].map { $0.transformed(place) }
        let pomPart = part([head(ball, S(.metal, 0xF6CE5C))].map { $0.transformed(place) }, sway: .pom, pivot: (place * SIMD4(apex, 1)).xyz)
        let cols: [(UInt32, Float, Float, Float)] = [(0x38B6B0, 0.12, 0.04, 0.34), (0xF28A52, -0.10, 0.05, 0.30), (0xE9739B, 0.02, -0.12, 0.26)]
        let streamers = part(cols.map { c in head(streamer(c.1, c.2, c.3), S(.satin, c.0)).transformed(place) }, sway: .streamer, pivot: (place * SIMD4(apex, 1)).xyz)
        return OutfitModel(id: "partyhat", parts: [part(hatParts + [head(strap, S(.satin, 0xE9739B))]), pomPart, streamers], anchor: Fit.headCentre)
    }

    // 3. top hat ------------------------------------------------------------------------------------------------------
    static func topHat() -> OutfitModel {
        func lr(_ y: Float, _ r: Float, rzK: Float = 0.96) -> MeshKit.Ring { MeshKit.Ring(y: y, rx: r, rz: r * rzK, cz: 0) }
        let crownRings = [lr(0.0, 0.54), lr(0.03, 0.57), lr(0.4, 0.575), lr(0.74, 0.55), lr(0.805, 0.53), lr(0.835, 0.47), lr(0.848, 0.33), lr(0.852, 0.14), lr(0.853, 1e-4)]
        let crown = MeshKit.lathe(crownRings, segs: 40, steps: 32)
        let brimRings = [lr(0.04, 0.56, rzK: 0.97), lr(0.04, 0.85, rzK: 0.93), lr(0.055, 1.0, rzK: 0.92), lr(0.075, 1.07, rzK: 0.92), lr(0.04, 1.075, rzK: 0.92), lr(-0.006, 1.03, rzK: 0.92), lr(-0.016, 0.9, rzK: 0.93), lr(-0.016, 0.58, rzK: 0.97)]
        let brim = MeshKit.lathe(brimRings, segs: 44, steps: 24)
        let bandRings = [lr(0.07, 0.585), lr(0.085, 0.592), lr(0.2, 0.592), lr(0.3, 0.592), lr(0.315, 0.585)]
        let band = MeshKit.lathe(bandRings, segs: 40, steps: 6)
        // buckle: gold frame with a tongue, on the front of the band
        func bar(_ x: Float, _ y: Float, _ w: Float, _ hh: Float) -> OMesh {
            MeshKit.superellipsoid(centre: SIMD3(x, y, 0.605), half: SIMD3(w, hh, 0.02), exponent: 0.3, segs: 10, rings: 6)
        }
        let buckle = [bar(0, 0.25, 0.1, 0.012), bar(0, 0.13, 0.1, 0.012), bar(-0.1, 0.19, 0.012, 0.062), bar(0.1, 0.19, 0.012, 0.062), bar(0, 0.19, 0.012, 0.062)]
        let place = translation(SIMD3(0, 2.745, 0.08)) * float4x4(simd_quatf(angle: -0.10, axis: SIMD3(1, 0, 0))) * float4x4(simd_quatf(angle: 0.04, axis: SIMD3(0, 0, 1)))
        var ms = [head(crown, S(.satin, 0x1A1A1F)), head(brim, S(.satin, 0x16161A)), head(band, S(.satin, 0xB8323A))]
        ms += buckle.map { head($0, S(.metal, 0xE2B93B)) }
        return OutfitModel(id: "tophat", parts: [part(ms.map { $0.transformed(place) })], anchor: Fit.headCentre)
    }

    // 4. headphones ---------------------------------------------------------------------------------------------------
    static func headphones() -> OutfitModel {
        let cupX: Float = 1.17, cupY: Float = 1.80, cupZ: Float = 0.06
        // arch over the head: follows the silhouette 0.11 outside
        func archSide(_ s: Float) -> [SIMD3<Float>] {
            [2.02, 2.18, 2.34, 2.5, 2.64, 2.76, 2.86].map { y in SIMD3(s * (Fit.halfWidth(y) + 0.085), y, 0.07) }
        }
        let pts = archSide(-1) + [SIMD3(-0.2, 2.97, 0.08), SIMD3(0, 3.0, 0.08), SIMD3(0.2, 2.97, 0.08)] + archSide(1).reversed()
        let band = MeshKit.tube(pts, segs: 10, steps: 60, up: SIMD3(0, 0, 1), radius: { _ in SIMD2(0.05, 0.036) })
        let sleeve = MeshKit.tube(Array(pts[4...10]), segs: 10, steps: 24, up: SIMD3(0, 0, 1), radius: { _ in SIMD2(0.062, 0.048) })
        var ms: [OMesh] = [head(band, S(.plastic, 0x646A74)), head(sleeve, S(.satin, 0x2C2F35))]
        var glow: [OMesh] = []
        for s: Float in [-1, 1] {
            let place = translation(SIMD3(s * cupX, cupY, cupZ)) * float4x4(simd_quatf(angle: s * 0.12, axis: SIMD3(0, 0, 1)))
            let cup = MeshKit.superellipsoid(centre: .zero, half: SIMD3(0.14, 0.37, 0.34), exponent: 0.5, segs: 32, rings: 20)
            let pad = MeshKit.superellipsoid(centre: SIMD3(-s * 0.1, 0, 0), half: SIMD3(0.075, 0.31, 0.285), exponent: 0.5, segs: 20, rings: 12)
            let inlay = MeshKit.superellipsoid(centre: SIMD3(s * 0.115, 0, 0), half: SIMD3(0.035, 0.27, 0.245), exponent: 0.7, segs: 24, rings: 12)
            let ring = MeshKit.tube((0..<24).map { i in let a = Float(i) / 24 * 2 * .pi; return SIMD3(s * 0.158, 0.285 * cos(a), 0.262 * sin(a)) }, closed: true, segs: 6, steps: 48, up: SIMD3(s, 0, 0), radius: { _ in SIMD2(0.02, 0.02) })
            let yoke = MeshKit.tube([SIMD3(0, 0.2, 0), SIMD3(0, 0.34, 0.0), SIMD3(-s * 0.03, 0.48, 0)], segs: 8, steps: 10, radius: { _ in SIMD2(0.045, 0.045) })
            ms.append(head(cup, S(.plastic, 0xD6582B)).transformed(place))
            ms.append(head(pad, S(.satin, 0x2A2C31)).transformed(place))
            ms.append(head(inlay, S(.plastic, 0xFF9A5C)).transformed(place))
            glow.append(head(ring, S(.emissive, 0xFFB46A, glow: 1)).transformed(place))
            ms.append(head(yoke, S(.plastic, 0x646A74)).transformed(place))
        }
        return OutfitModel(id: "headphones", parts: [part(ms), part(glow)], anchor: Fit.headCentre)
    }

    // 5/6. glasses ----------------------------------------------------------------------------------------------------
    private static let gC = SIMD3<Float>(0, 1.86, 0.06), gR: Float = 1.2
    /// Lens frame on the sphere (gC, gR): centre direction yaw, angular radius `a0`, shape `sh(phi)` (1 = circle).
    private static func lensPoint(_ s: Float, _ lx: Float, _ a0: Float, _ phi: Float, _ k: Float, _ sh: (Float) -> Float, dy: Float = 0) -> SIMD3<Float> {
        let yaw = asin(lx / gR) * s
        let d0 = SIMD3(sin(yaw), 0, cos(yaw))
        let e2 = simd_normalize(simd_cross(d0, SIMD3(0, 1, 0)))
        let e1 = SIMD3<Float>(0, 1, 0)
        let al = a0 * sh(phi) * k
        let dir = d0 * cos(al) + (e2 * cos(phi) + e1 * sin(phi)) * sin(al)
        return gC + dir * gR + SIMD3(0, dy, 0)
    }

    private static func glassesFrame(s: Float, lx: Float, a0: Float, sh: @escaping (Float) -> Float, rim: SIMD2<Float>, dy: Float) -> OMesh {
        let pts = (0..<48).map { i in lensPoint(s, lx, a0, Float(i) / 48 * 2 * .pi, 1, sh, dy: dy) }
        let d0 = SIMD3<Float>(sin(asin(lx / gR) * s), 0, cos(asin(lx / gR) * s))
        return MeshKit.tube(pts, closed: true, segs: 10, steps: 48, up: d0, radius: { _ in rim })
    }

    private static func lensDisc(s: Float, lx: Float, a0: Float, sh: @escaping (Float) -> Float, dy: Float) -> OMesh {
        let m = MeshKit.surface(nu: 40, nv: 6) { u, v in lensPoint(s, lx, a0, u * 2 * .pi, v, sh, dy: dy) }
        return MeshKit.outward(m, from: gC)
    }

    /// Arm that leaves the lens corner, runs along the head surface (pad hugging the fur) and ends at the ear.
    private static func temple(s: Float, from p0: SIMD3<Float>, r: Float) -> OMesh {
        let y = p0.y
        func at(_ deg: Float, _ pad: Float) -> SIMD3<Float> {
            let ring = Fit.ring(y, pad: pad)
            let a = deg * .pi / 180
            return SIMD3(s * ring.rx * sin(a), y, ring.cz + ring.rz * cos(a))
        }
        let pts = [p0, at(50, r + 0.05), at(66, r + 0.02), at(80, r * 0.9 + 0.012), at(94, r * 0.8 + 0.008), at(106, r * 0.7)]
        return MeshKit.tube(pts, segs: 8, steps: 24, radius: { t in SIMD2(r, r * (1 - 0.15 * t)) })
    }

    static func sunglasses() -> OutfitModel {
        let sh: (Float) -> Float = { phi in
            // squarish: superellipse with a wider-than-tall aspect
            let c = abs(cos(phi)) / 1.12, sn = abs(sin(phi)) / 0.86
            return 1 / pow(pow(c, 3.4) + pow(sn, 3.4), 1 / 3.4)
        }
        let lx: Float = 0.48, a0: Float = 0.235, dy: Float = 0
        let frameStyle = S(.plastic, 0x0E0F12)
        var fr: [OMesh] = [], lens: [OMesh] = []
        for s: Float in [-1, 1] {
            fr.append(head(glassesFrame(s: s, lx: lx, a0: a0, sh: sh, rim: SIMD2(0.04, 0.04), dy: dy), frameStyle))
            lens.append(head(lensDisc(s: s, lx: lx, a0: a0 * 0.96, sh: sh, dy: dy), S(.glass, 0x0A1424, alpha: 0.88)))
            let outer = lensPoint(s, lx, a0, s > 0 ? 0 : .pi, 1, sh, dy: dy)
            fr.append(head(temple(s: s, from: outer + SIMD3(0, 0.03, 0), r: 0.05), frameStyle))
        }
        let bridge = MeshKit.tube([SIMD3(-0.2, 1.93, 1.13), SIMD3(-0.08, 1.99, 1.17), SIMD3(0.08, 1.99, 1.17), SIMD3(0.2, 1.93, 1.13)], segs: 8, radius: { _ in SIMD2(0.03, 0.026) })
        fr.append(head(bridge, frameStyle))
        return OutfitModel(id: "sunglasses", parts: [part(fr), part(lens, pass: .glass)], anchor: SIMD3(0, 1.86, 0.6))
    }

    static func roundGlasses() -> OutfitModel {
        let sh: (Float) -> Float = { _ in 1 }
        let lx: Float = 0.47, a0: Float = 0.215
        let gold = S(.metal, 0xD9A93F)
        var fr: [OMesh] = [], lens: [OMesh] = []
        for s: Float in [-1, 1] {
            fr.append(head(glassesFrame(s: s, lx: lx, a0: a0, sh: sh, rim: SIMD2(0.021, 0.021), dy: 0), gold))
            lens.append(head(lensDisc(s: s, lx: lx, a0: a0 * 0.99, sh: sh, dy: 0), S(.glass, 0xDDEBF5, alpha: 0.10)))
            let outer = lensPoint(s, lx, a0, s > 0 ? 0 : .pi, 1, sh)
            fr.append(head(temple(s: s, from: outer, r: 0.03), gold))
        }
        let bridge = MeshKit.tube([SIMD3(-0.25, 1.9, 1.1), SIMD3(-0.12, 1.99, 1.16), SIMD3(0.12, 1.99, 1.16), SIMD3(0.25, 1.9, 1.1)], segs: 8, radius: { _ in SIMD2(0.02, 0.02) })
        fr.append(head(bridge, gold))
        return OutfitModel(id: "roundglasses", parts: [part(fr), part(lens, pass: .glass)], anchor: SIMD3(0, 1.86, 0.6))
    }

    // 7. scarf --------------------------------------------------------------------------------------------------------
    static func scarf() -> OutfitModel {
        let teal: UInt32 = 0x2FA39B, cream: UInt32 = 0xF4EBD6
        let r = Fit.ring(1.25, pad: 0.1)
        let loop = (0..<36).map { i -> SIMD3<Float> in
            let a = Float(i) / 36 * 2 * .pi
            return SIMD3(r.rx * sin(a), 1.235 + 0.085 * (1 - cos(a)) / 2, r.cz + r.rz * cos(a))
        }
        let band = MeshKit.tube(loop, closed: true, segs: 14, steps: 72, radius: { t in SIMD2(0.155 + 0.01 * sin(t * 2 * .pi * 7), 0.17) }, uvScale: SIMD2(1, 1))
        let knotC = SIMD3<Float>(0.40, 1.19, Fit.front(0.4, 1.19) + 0.09)
        // chunky knot: a fat rounded body with two crossing wraps of cloth round it
        let knot = MeshKit.ellipsoid(centre: knotC, radii: SIMD3(0.29, 0.25, 0.22), segs: 24, rings: 14, bump: { smoothBump($0, 0.05) })
        func wrap(_ tilt: Float) -> OMesh {
            let m = MeshKit.rotate(tilt, axis: SIMD3(0, 0, 1), about: knotC)
            let pts = (0..<20).map { i -> SIMD3<Float> in let a = Float(i) / 20 * 2 * .pi; return knotC + SIMD3(0.30 * sin(a), 0.0, 0.245 * cos(a)) }
            return MeshKit.tube(pts, closed: true, segs: 8, steps: 40, radius: { _ in SIMD2(0.06, 0.08) }).transformed(m)
        }
        let wraps = [wrap(0.5), wrap(-0.5)]
        func tail(x0: Float, x1: Float, yEnd: Float, zPad: Float) -> OMesh {
            let ys: [Float] = [1.14, 1.0, 0.86, 0.72, yEnd]
            let pts = ys.enumerated().map { (i, y) -> SIMD3<Float> in
                let t = Float(i) / Float(ys.count - 1)
                let x = x0 + (x1 - x0) * t
                return SIMD3(x, y, Fit.front(x, y) + zPad)
            }
            return MeshKit.tube(pts, segs: 8, steps: 24, up: SIMD3(0, 0, 1), radius: { _ in SIMD2(0.15, 0.036) }, uvScale: SIMD2(1, 1))
        }
        let st = S(.fabric, teal, hex2: cream, pattern: .stripes, count: 13)
        let tA = neck(tail(x0: 0.44, x1: 0.50, yEnd: 0.5, zPad: 0.075), S(.fabric, teal, hex2: cream, pattern: .stripes, count: 7))
        let tB = neck(tail(x0: 0.30, x1: 0.27, yEnd: 0.62, zPad: 0.095), S(.fabric, teal, hex2: cream, pattern: .stripes, count: 6))
        return OutfitModel(id: "scarf", parts: [part([neck(band, st), neck(knot, S(.fabric, teal, pattern: .knit, count: 1))] + wraps.map { neck($0, S(.fabric, teal, hex2: cream, pattern: .stripes, count: 3)) }),
                                                 part([tA], sway: .tailA, pivot: knotC), part([tB], sway: .tailB, pivot: knotC)],
                           anchor: SIMD3(0, 1.25, 0.3))
    }

    // 8. bow tie ------------------------------------------------------------------------------------------------------
    static func bowTie() -> OutfitModel {
        let navy: UInt32 = 0x1F2F86
        let cy: Float = 1.2, cz = Fit.front(0, 1.2) + 0.075
        func wing(_ s: Float) -> OMesh {
            let e: Float = 0.6
            func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
            let m = MeshKit.surface(nu: 36, nv: 24) { u, v in
                let a = (u - 0.5) * 2 * .pi, b = (v - 0.5) * .pi
                var p = SIMD3(0.42 * sp(cos(b)) * sp(sin(a)), 0.25 * sp(sin(b)), 0.095 * sp(cos(b)) * sp(cos(a)))
                let k = min(1, abs(p.x) / 0.32)
                p.y *= 0.30 + 0.70 * k
                p.z *= 0.7 + 0.5 * k
                let x = p.x + 0.40 * s
                return SIMD3(x, cy + p.y + 0.05 * abs(x), cz + p.z - 0.30 * x * x)
            }
            return MeshKit.outward(m, from: SIMD3(0.4 * s, cy, cz - 0.1))
        }
        let knot = MeshKit.ellipsoid(centre: SIMD3(0, cy, cz + 0.015), radii: SIMD3(0.13, 0.15, 0.1), segs: 20, rings: 12)
        let style = S(.satin, navy, hex2: 0xFFFFFF, pattern: .dots, count: 2.6)
        let parts = part([neck(wing(-1), style), neck(wing(1), style), neck(knot, S(.satin, 0x2C40B0))], sway: .tie, pivot: SIMD3(0, cy, cz))
        return OutfitModel(id: "bowtie", parts: [parts], anchor: SIMD3(0, cy, cz))
    }

    // 9. backpack -----------------------------------------------------------------------------------------------------
    static func backpack() -> OutfitModel {
        let canvas: UInt32 = 0xD79A2B
        let bagC = SIMD3<Float>(0, 0.76, -1.0)
        let bag = MeshKit.superellipsoid(centre: bagC, half: SIMD3(0.90, 0.52, 0.31), exponent: 0.34, segs: 36, rings: 20)
        let flap = MeshKit.superellipsoid(centre: SIMD3(0, 1.0, -1.0), half: SIMD3(0.86, 0.26, 0.37), exponent: 0.34, segs: 30, rings: 16)
        var ms: [OMesh] = [bodyOnly(bag, S(.canvas, canvas, pattern: .weave, count: 6)), bodyOnly(flap, S(.canvas, 0xC4871F, pattern: .weave, count: 6))]
        for s: Float in [-1, 1] {
            let pocket = MeshKit.superellipsoid(centre: SIMD3(s * 0.95, 0.52, -0.9), half: SIMD3(0.12, 0.26, 0.24), exponent: 0.4, segs: 16, rings: 10)
            ms.append(bodyOnly(pocket, S(.canvas, 0xC4871F, pattern: .weave, count: 6)))
        }
        // shoulder straps: bag top, over the shoulder, down the chest IN FRONT of the flippers to the chest buckle
        func strap(_ s: Float) -> OMesh {
            let f0 = Fit.front(0.55, 1.1) + 0.06, f1 = Fit.front(0.55, 0.93) + 0.065, f2 = Fit.front(0.5, 0.78) + 0.065
            let pts: [SIMD3<Float>] = [SIMD3(0.5, 1.22, -0.62), SIMD3(0.62, 1.2, -0.25), SIMD3(0.66, 1.15, 0.12), SIMD3(0.6, 1.1, f0 - 0.2), SIMD3(0.56, 1.02, f0),
                                       SIMD3(0.55, 0.93, f1), SIMD3(0.52, 0.78, f2)]
                .map { SIMD3($0.x * s, $0.y, $0.z) }
            return MeshKit.tube(pts, segs: 8, steps: 40, upFn: { p in Fit.outwardRef(p) }, radius: { t in SIMD2(0.062, 0.02 + 0.0 * t) })
        }
        let brown = S(.fabric, 0x7A4A22)
        let strapMeshes = [strap(-1), strap(1)].map { neck($0, brown) }
        // chest strap + buckle
        let cf = Fit.front(0, 0.93) + 0.085
        let chest = MeshKit.tube([SIMD3(-0.58, 0.935, Fit.front(0.55, 0.93) + 0.07), SIMD3(-0.3, 0.93, Fit.front(0.3, 0.93) + 0.08), SIMD3(0.3, 0.93, Fit.front(0.3, 0.93) + 0.08), SIMD3(0.58, 0.935, Fit.front(0.55, 0.93) + 0.07)],
                                 segs: 8, steps: 20, up: SIMD3(0, 0, 1), radius: { _ in SIMD2(0.03, 0.018) })
        let buckle = MeshKit.superellipsoid(centre: SIMD3(0, 0.93, cf + 0.005), half: SIMD3(0.055, 0.04, 0.02), exponent: 0.3, segs: 12, rings: 8)
        ms += strapMeshes
        ms.append(neck(chest, brown))
        return OutfitModel(id: "backpack", parts: [part(ms), part([neck(buckle, S(.metal, 0xC9CED6))])], anchor: SIMD3(0, 0.8, -0.7))
    }

    // 10. hair bow ----------------------------------------------------------------------------------------------------
    /// A small pink ribbon bow perched on the top-side of the head (toward the penguin's left ear), tilted a little.
    /// Low on purpose (it barely rises above the fur), so it does not need a hit-area box.
    static func hairBow() -> OutfitModel {
        let pink: UInt32 = 0xFFF2F6, deep: UInt32 = 0xE0457F   // cream bow, rose knot: shows on black and on pink fur
        // local frame: wings along x, face toward +z, origin = knot centre
        func wing(_ s: Float) -> OMesh {
            let e: Float = 0.62
            func sp(_ x: Float) -> Float { (x < 0 ? -1 : 1) * pow(abs(x), e) }
            let m = MeshKit.surface(nu: 32, nv: 22) { u, v in
                let a = (u - 0.5) * 2 * .pi, b = (v - 0.5) * .pi
                var p = SIMD3(0.27 * sp(cos(b)) * sp(sin(a)), 0.20 * sp(sin(b)), 0.065 * sp(cos(b)) * sp(cos(a)))
                let k = min(1, abs(p.x) / 0.2)
                p.y *= 0.28 + 0.72 * k
                p.z *= 0.65 + 0.55 * k
                return SIMD3(p.x + 0.26 * s, p.y, p.z)
            }
            return MeshKit.outward(m, from: SIMD3(0.26 * s, 0, -0.1))
        }
        func tail(_ s: Float) -> OMesh {
            let pts: [SIMD3<Float>] = [SIMD3(0.02 * s, -0.03, -0.01), SIMD3(0.07 * s, -0.14, -0.03), SIMD3(0.14 * s, -0.25, -0.05), SIMD3(0.19 * s, -0.33, -0.06)]
            return MeshKit.tube(pts, segs: 6, steps: 16, up: SIMD3(0, 0, 1), radius: { t in SIMD2(0.055 - 0.012 * t, 0.014) })
        }
        let knot = MeshKit.ellipsoid(centre: SIMD3(0, 0, 0.01), radii: SIMD3(0.09, 0.105, 0.08), segs: 18, rings: 12)
        let c = SIMD3<Float>(0.50, 2.72, Fit.ring(2.70, pad: 0).cz + 0.10)
        let place = translation(c) * float4x4(simd_quatf(angle: -0.38, axis: SIMD3(0, 0, 1))) * float4x4(simd_quatf(angle: -0.16, axis: SIMD3(1, 0, 0))) * float4x4(diagonal: SIMD4(1.45, 1.45, 1.45, 1))
        let satin = S(.satin, pink, hex2: 0xF07AA6, pattern: .dots, count: 3.2)
        let ms = [head(wing(-1), satin), head(wing(1), satin), head(tail(-1), S(.satin, pink)), head(tail(1), S(.satin, pink)),
                  head(knot, S(.satin, deep))].map { $0.transformed(place) }
        return OutfitModel(id: "hairbow", parts: [part(ms, sway: .tie, pivot: c)], anchor: c)
    }
}

extension SIMD4 where Scalar == Float {
    var xyz: SIMD3<Float> { SIMD3(x, y, z) }
}
