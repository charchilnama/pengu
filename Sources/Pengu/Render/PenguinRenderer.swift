import Foundation
import Metal
import MetalKit
import simd

// MARK: - math

func perspective(fovyDeg: Float, aspect: Float, near: Float, far: Float) -> float4x4 {
    let y = 1 / tan(fovyDeg * .pi / 360)
    let x = y / aspect
    let z = far / (near - far)
    return float4x4(columns: (SIMD4(x, 0, 0, 0), SIMD4(0, y, 0, 0), SIMD4(0, 0, z, -1), SIMD4(0, 0, z * near, 0)))
}

func lookAt(eye: SIMD3<Float>, target: SIMD3<Float>, up: SIMD3<Float> = SIMD3(0, 1, 0)) -> float4x4 {
    let z = normalize(eye - target)
    let x = normalize(cross(up, z))
    let y = cross(z, x)
    return float4x4(columns: (SIMD4(x.x, y.x, z.x, 0), SIMD4(x.y, y.y, z.y, 0), SIMD4(x.z, y.z, z.z, 0),
                              SIMD4(-dot(x, eye), -dot(y, eye), -dot(z, eye), 1)))
}

func translation(_ t: SIMD3<Float>) -> float4x4 {
    var m = matrix_identity_float4x4
    m.columns.3 = SIMD4(t.x, t.y, t.z, 1)
    return m
}

func scaling(_ s: SIMD3<Float>) -> float4x4 { float4x4(diagonal: SIMD4(s.x, s.y, s.z, 1)) }

/// three.js Euler order 'XYZ': R = Rx * Ry * Rz.
func eulerXYZ(_ e: SIMD3<Float>) -> float4x4 {
    let rx = float4x4(simd_quatf(angle: e.x, axis: SIMD3(1, 0, 0)))
    let ry = float4x4(simd_quatf(angle: e.y, axis: SIMD3(0, 1, 0)))
    let rz = float4x4(simd_quatf(angle: e.z, axis: SIMD3(0, 0, 1)))
    return rx * ry * rz
}

/// sRGB hex -> linear rgb (three.js converts hex colours to its linear working space).
func linearHex(_ hex: UInt32, _ intensity: Float = 1) -> SIMD4<Float> {
    func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    let r = Float((hex >> 16) & 0xff) / 255, g = Float((hex >> 8) & 0xff) / 255, b = Float(hex & 0xff) / 255
    return SIMD4(lin(r) * intensity, lin(g) * intensity, lin(b) * intensity, 0)
}

// MARK: - GPU structs (layout must match PenguinShaders.metal)

struct FrameU {
    var viewProj = matrix_identity_float4x4
    var camPos = SIMD4<Float>(0, 0, 0, 1)
    var keyDir = SIMD4<Float>(), keyCol = SIMD4<Float>()
    var fillDir = SIMD4<Float>(), fillCol = SIMD4<Float>()
    var rimDir = SIMD4<Float>(), rimCol = SIMD4<Float>()
    var backDir = SIMD4<Float>(), backCol = SIMD4<Float>()
    var hemiSky = SIMD4<Float>(), hemiGround = SIMD4<Float>()
    var envAmbient = SIMD4<Float>()
    var misc = SIMD4<Float>()
}

struct DrawU {
    var model = matrix_identity_float4x4
    var normalMat = matrix_identity_float4x4
    var headMatrix = matrix_identity_float4x4
    var headRange = SIMD4<Float>(1, 0, 0, 0)
    var baseColor = SIMD4<Float>(1, 1, 1, 1)
    var furLength: Float = 0, inset: Float = 0, shellCount: Float = 1, gravity: Float = 0
    var comb: Float = 0, seatGravity: Float = 1, seatFloor: Float = -1000, clump: Float = 0
    var seatY = SIMD4<Float>(0, 0.01, 0, 0)
    var combDir = SIMD4<Float>(0, -1, 0, 0)
    var strandScale: Float = 1, rootShade: Float = 1, tipLift: Float = 0, tipGrey: Float = 0
    var specular: Float = 1, roughness: Float = 1, flowAlign: Float = 1, fragLenCut: Float = 0
    var partDark: Float = 0, bareLift: Float = 1, ivoryScale: Float = 1, ivoryWarm: Float = 0
    var isShell: Int32 = 0, hasMaps: Int32 = 0, hasMap: Int32 = 0, useVColor: Int32 = 0
    var kind: Int32 = 1
    var clearcoat: Float = 0, pad1: Float = 0, pad2: Float = 0, blush: Float = 0   // pad1: eye-patch fur (0 open ... 1 closed), body shells only
    var tintCol = SIMD4<Float>(0.98, 0.48, 0.63, 0.52)
}

/// Local transform override for a rig node (three.js semantics: T * R(XYZ) * S).
struct NodePose {
    var position: SIMD3<Float>
    var rotation: SIMD3<Float>
    var scale: SIMD3<Float>
}

// MARK: - renderer

/// Renders the approved penguin (output-10 geometry, fur v6b) with Metal. Owns no window:
/// call `encode` inside any render pass (MTKView or offscreen).
final class PenguinRenderer {
    static let neckPivot = SIMD3<Float>(0, 1.35, 0)
    static let neckRange = SIMD2<Float>(1.2, 1.5)
    static let flipperRest: Float = 0.6

    let device: MTLDevice
    let sampleCount: Int
    private let pipeline: MTLRenderPipelineState
    private let shadowPipeline: MTLRenderPipelineState
    private let spritePipeline: MTLRenderPipelineState
    private let spriteAtlas: MTLTexture
    private var spriteBufs: [MTLBuffer] = []   // ring: the GPU may still read last frames' instances
    private var spriteRing = 0
    static let maxSprites = 128
    private let noDepthState: MTLDepthStencilState
    private var arcVB: MTLBuffer!, arcIB: MTLBuffer!
    /// FACE meshes (unit size, built once): soft bar (x -1...1), sphere, teardrop (tip toward +x).
    private struct SimpleMesh { var vb: MTLBuffer; var ib: MTLBuffer; var count: Int }
    private var barMesh: SimpleMesh?, ballMesh: SimpleMesh?, dropMesh: SimpleMesh?
    private var beakLowerIndex: Int?
    private var beakLo = SIMD3<Float>(repeating: 0), beakHi = SIMD3<Float>(repeating: 0)
    private var arcIndexCount = 0
    private struct EyeSide { var centre: SIMD3<Float>; var nodes: [Int] }
    private var eyeSides: [EyeSide] = []
    private var eyeRestMatrix: [Int: float4x4] = [:]   // node -> rest matrix in head space
    private var headIndex: Int?
    private var eyeNodeSet: Set<Int> = []
    private let depthState: MTLDepthStencilState
    private let glb: GLB
    private var vbufs: [MTLBuffer] = []
    private var ibufs: [MTLBuffer] = []
    private var albedo: [Int: MTLTexture] = [:]
    private let lengthMap: MTLTexture, flowMap: MTLTexture, strands: MTLTexture, clumps: MTLTexture
    private let white: MTLTexture
    private let params: [String: Any]
    private var parent: [Int: Int] = [:]
    private let nodeIndex: [String: Int]
    /// OUTFIT 3D: the accessory pass (nil when the shader failed to build: the penguin still draws, just without items).
    private var outfitRenderer: OutfitRenderer?
    /// Why the outfit pass is unavailable (shader / pipeline error), for logs and the lab.
    private(set) var outfitError: String?

    /// Pose overrides by GLB node name (local transform). Flippers: rotation is the animator's
    /// shoulder rotation (rest = (0, 0, +/-flipperRest)), composed with the model's counter-rotation.
    var pose: [String: NodePose] = [:]
    var bend = true
    var mask = false
    var envAmbient: Float = 1.5
    var envSpec: Float = 0.45

    // ---- Inputs driven each frame by the caller (N1 API; see PenguinBridge) ----
    /// Eye openness 0...1 (blink): scales the open eyes (and their highlights) on y about the eye centre.
    /// Open eyes are not drawn at <= 0.02.
    var eyeOpen: Float = 1
    /// Happy "^ ^" closed eyes 0...1 (uniform scale of the arcs, not drawn at <= 0.02). Independent of `eyeOpen`:
    /// the animator hides the open eyes (eyeOpen = 0) while happy.
    var happyEyes: Float = 0
    /// FACE (couple scenes): brows per eye (-1 sad inner end up ... +1 angry inner end down, 0 = not drawn), both brows up/down,
    /// `> <` squeezed eyes, `— —` flat closed eyes, tongue on the lower beak, tears, cheek blush multiplier, lowered upper lids (all 0...1).
    /// The caller hides the open eyes (eyeOpen = 0) while squeeze / lineEyes > 0.
    var browL: Float = 0, browR: Float = 0, browLift: Float = 0
    var squeeze: Float = 0, lineEyes: Float = 0, tongue: Float = 0, tear: Float = 0, blush: Float = 0, lidDroop: Float = 0
    /// Gaze direction -1...1 (x = towards screen right for a viewer in front, y = up) for the eyes, from the cursor.
    /// Moves each open eye (and its highlights) inside its socket, clamped to the unit square.
    var gaze = SIMD2<Float>(0, 0)
    /// Draw the soft contact shadow on the ground plane y = 0 (follows root x/z, shrinks and fades when the root is lifted).
    var shadow = true
    /// Fur shell count multiplier (fewer shells at small sizes), min 6 shells per part. Total fur length is unchanged
    /// (the shader derives the shell height from iid / shellCount). See `recommendedShellScale(pixelHeight:)`.
    var shellScale: Float = 1
    /// Worn 3D accessories this frame (set by the outfit logic: id + fade) and their live secondary motion.
    /// Couple mode: 1 turns the dark fur pink (the "her" penguin), 0 = the classic black penguin.
    var furPink: Float = 0
    /// Pink of the "her" fur: linear rgb and the brightness floor (soft, light pink).
    var furTint = SIMD4<Float>(0.98, 0.48, 0.63, 0.52)
    var outfit: [OutfitWear] = []
    var outfitMotion = OutfitSwayState()
    /// Extra yaw added to the root (rad): the panel preview's turntable. 0 for the desktop pet.
    var rootYawOffset: Float = 0
    /// Props and particles around the penguin this frame (set by the brain from the playing reaction; drawn by the sprite pass).
    var sprites: [ReactionSprite] = []

    /// `library` must contain vs_main / fs_main (app: default library; spike: compiled from source).
    init(device: MTLDevice, library: MTLLibrary, assets: URL, sampleCount: Int = 4, colorFormat: MTLPixelFormat = .bgra8Unorm) throws {
        self.device = device
        self.sampleCount = sampleCount
        glb = try GLB(data: Data(contentsOf: assets.appendingPathComponent("blockout.glb")))
        params = try JSONSerialization.jsonObject(with: Data(contentsOf: assets.appendingPathComponent("params.json"))) as! [String: Any]

        let lib = library
        let vd = MTLVertexDescriptor()
        let fmts: [MTLVertexFormat] = [.float3, .float3, .float2, .float4]
        let offs = [0, 12, 24, 32]
        for i in 0..<4 { vd.attributes[i].format = fmts[i]; vd.attributes[i].offset = offs[i]; vd.attributes[i].bufferIndex = 0 }
        vd.layouts[0].stride = 48
        let pd = MTLRenderPipelineDescriptor()
        pd.vertexFunction = lib.makeFunction(name: "vs_main")
        pd.fragmentFunction = lib.makeFunction(name: "fs_main")
        pd.vertexDescriptor = vd
        pd.colorAttachments[0].pixelFormat = colorFormat
        pd.depthAttachmentPixelFormat = .depth32Float
        pd.rasterSampleCount = sampleCount
        pipeline = try device.makeRenderPipelineState(descriptor: pd)

        let sd = MTLRenderPipelineDescriptor()
        sd.vertexFunction = lib.makeFunction(name: "vs_shadow")
        sd.fragmentFunction = lib.makeFunction(name: "fs_shadow")
        sd.colorAttachments[0].pixelFormat = colorFormat
        sd.colorAttachments[0].isBlendingEnabled = true
        sd.colorAttachments[0].sourceRGBBlendFactor = .one
        sd.colorAttachments[0].destinationRGBBlendFactor = .oneMinusSourceAlpha
        sd.colorAttachments[0].sourceAlphaBlendFactor = .one
        sd.colorAttachments[0].destinationAlphaBlendFactor = .oneMinusSourceAlpha
        sd.depthAttachmentPixelFormat = .depth32Float
        sd.rasterSampleCount = sampleCount
        shadowPipeline = try device.makeRenderPipelineState(descriptor: sd)
        let spd = MTLRenderPipelineDescriptor()
        spd.vertexFunction = lib.makeFunction(name: "vs_sprite")
        spd.fragmentFunction = lib.makeFunction(name: "fs_sprite")
        spd.colorAttachments[0] = sd.colorAttachments[0]
        spd.depthAttachmentPixelFormat = .depth32Float
        spd.rasterSampleCount = sampleCount
        spritePipeline = try device.makeRenderPipelineState(descriptor: spd)
        SpriteAtlas.configure(folder: assets.deletingLastPathComponent().appendingPathComponent("sprites"))
        spriteAtlas = SpriteAtlas.makeTexture(device: device)
        for _ in 0..<8 { spriteBufs.append(device.makeBuffer(length: Self.maxSprites * MemoryLayout<SpriteInst>.stride, options: .storageModeShared)!) }
        let nd = MTLDepthStencilDescriptor()
        nd.depthCompareFunction = .always
        nd.isDepthWriteEnabled = false
        noDepthState = device.makeDepthStencilState(descriptor: nd)!
        let dd = MTLDepthStencilDescriptor()
        dd.depthCompareFunction = .less
        dd.isDepthWriteEnabled = true
        depthState = device.makeDepthStencilState(descriptor: dd)!

        for m in glb.meshes {
            vbufs.append(device.makeBuffer(bytes: m.vertices, length: m.vertices.count * 4)!)
            ibufs.append(device.makeBuffer(bytes: m.indices, length: m.indices.count * 4)!)
        }
        let loader = MTKTextureLoader(device: device)
        for (i, img) in glb.images.enumerated() {
            albedo[i] = try loader.newTexture(data: img, options: [.SRGB: true, .generateMipmaps: true, .textureStorageMode: MTLStorageMode.private.rawValue])
        }
        let linearOpts: [MTKTextureLoader.Option: Any] = [.SRGB: false, .generateMipmaps: false]
        lengthMap = try loader.newTexture(URL: assets.appendingPathComponent("length.png"), options: linearOpts)
        flowMap = try loader.newTexture(URL: assets.appendingPathComponent("flow.png"), options: linearOpts)

        func raw(_ name: String, size: Int, format: MTLPixelFormat, bpp: Int) throws -> MTLTexture {
            let data = try Data(contentsOf: assets.appendingPathComponent(name))
            let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: size, height: size, mipmapped: true)
            td.usage = [.shaderRead]
            let t = device.makeTexture(descriptor: td)!
            data.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, size, size), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: size * bpp) }
            return t
        }
        strands = try raw("strands_512.r8", size: 512, format: .r8Unorm, bpp: 1)
        clumps = try raw("clumps_256.rgba", size: 256, format: .rgba8Unorm, bpp: 4)
        let wd = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        white = device.makeTexture(descriptor: wd)!
        let px: [UInt8] = [255, 255, 255, 255]
        white.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: px, bytesPerRow: 4)
        let q = device.makeCommandQueue()!
        let cb = q.makeCommandBuffer()!
        let blit = cb.makeBlitCommandEncoder()!
        blit.generateMipmaps(for: strands)
        blit.generateMipmaps(for: clumps)
        blit.endEncoding()
        cb.commit()
        cb.waitUntilCompleted()

        for (i, n) in glb.nodes.enumerated() { for c in n.children { parent[c] = i } }
        nodeIndex = Dictionary(glb.nodes.enumerated().map { ($0.element.name, $0.offset) }, uniquingKeysWith: { a, _ in a })
        setupEyes()
        do { outfitRenderer = try OutfitRenderer(device: device, library: library, colorFormat: colorFormat, sampleCount: sampleCount) }
        catch { outfitError = "\(error)" }
    }

    // MARK: eyes

    private func restLocal(_ i: Int) -> float4x4 {
        let n = glb.nodes[i]
        return translation(n.translation) * float4x4(n.rotation) * scaling(n.scale)
    }

    /// Eye sockets (as the three.js loader): one per eye, at the eye mesh bounding-box centre in head space.
    private func setupEyes() {
        headIndex = nodeIndex["head"]
        guard let head = headIndex else { return }
        for side in ["L", "R"] {
            guard let ei = nodeIndex["eye_\(side)"], let mi = glb.nodes[ei].mesh else { continue }
            func headSpace(_ i: Int) -> float4x4 {
                var m = restLocal(i), c = i
                while let p = parent[c], p != head { m = restLocal(p) * m; c = p }
                return m
            }
            let em = headSpace(ei)
            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            let v = glb.meshes[mi].vertices
            for k in stride(from: 0, to: v.count, by: 12) {
                let p = SIMD3(v[k], v[k + 1], v[k + 2]); lo = pointwiseMin(lo, p); hi = pointwiseMax(hi, p)
            }
            let c4 = em * SIMD4((lo + hi) * 0.5, 1)
            var nodes = [ei]
            for n in ["hl_main_\(side)", "hl_small_\(side)"] { if let i = nodeIndex[n] { nodes.append(i) } }
            for i in nodes { eyeRestMatrix[i] = headSpace(i); eyeNodeSet.insert(i) }
            eyeSides.append(EyeSide(centre: SIMD3(c4.x, c4.y, c4.z), nodes: nodes))
        }
        // happy arc: three's TorusGeometry(0.09, 0.024, 10, 32, PI)
        let (R, r, rs, ts, arc) = (Float(0.09), Float(0.024), 10, 32, Float.pi)
        var verts: [Float] = [], idx: [UInt32] = []
        for j in 0...rs {
            for i in 0...ts {
                let u = Float(i) / Float(ts) * arc, v = Float(j) / Float(rs) * 2 * .pi
                let p = SIMD3((R + r * cos(v)) * cos(u), (R + r * cos(v)) * sin(u), r * sin(v))
                let n = normalize(p - SIMD3(R * cos(u), R * sin(u), 0))
                verts += [p.x, p.y, p.z, n.x, n.y, n.z, Float(i) / Float(ts), Float(j) / Float(rs), 1, 1, 1, 1]
            }
        }
        for j in 1...rs {
            for i in 1...ts {
                let a = UInt32((ts + 1) * j + i - 1), b = UInt32((ts + 1) * (j - 1) + i - 1)
                let c = UInt32((ts + 1) * (j - 1) + i), d = UInt32((ts + 1) * j + i)
                idx += [a, b, d, b, c, d]
            }
        }
        arcVB = device.makeBuffer(bytes: verts, length: verts.count * 4)!
        arcIB = device.makeBuffer(bytes: idx, length: idx.count * 4)!
        arcIndexCount = idx.count
        barMesh = makeRevolved { x in x.magnitude < 0.55 ? 1 : sqrt(max(0, 1 - pow((x.magnitude - 0.55) / 0.45, 2))) }
        ballMesh = makeRevolved { x in sqrt(max(0, 1 - x * x)) }
        dropMesh = makeRevolved { x in 0.78 * (1 - x) * sqrt(max(0, 1 - x * x)) * 0.9 + 0.0 }
        if let b0 = nodeIndex["beak_lower"], let bi = glb.nodes[b0].mesh != nil ? b0 : glb.nodes[b0].children.first(where: { glb.nodes[$0].mesh != nil }), let mi = glb.nodes[bi].mesh {
            beakLowerIndex = bi
            var lo = SIMD3<Float>(repeating: .infinity), hi = SIMD3<Float>(repeating: -.infinity)
            let v = glb.meshes[mi].vertices
            for k in stride(from: 0, to: v.count, by: 12) { let p = SIMD3(v[k], v[k + 1], v[k + 2]); lo = pointwiseMin(lo, p); hi = pointwiseMax(hi, p) }
            beakLo = lo; beakHi = hi
            if ProcessInfo.processInfo.environment["FACE_PRINT"] != nil { print("FACE beak lo", lo, "hi", hi, "eyes", eyeSides.map { $0.centre }) }
        }
    }

    /// Surface of revolution about the x axis with radius profile r(x), x in -1...1 (unit size; callers scale it).
    private func makeRevolved(_ profile: (Float) -> Float) -> SimpleMesh {
        let nx = 28, na = 14
        var verts: [Float] = [], idx: [UInt32] = []
        for i in 0...nx {
            let x = -1 + 2 * Float(i) / Float(nx)
            let r = profile(x)
            let e: Float = 0.002
            let dr = (profile(min(1, x + e)) - profile(max(-1, x - e))) / (min(1, x + e) - max(-1, x - e))
            for j in 0...na {
                let a = Float(j) / Float(na) * 2 * .pi
                let n = normalize(SIMD3(-dr, cos(a), sin(a)))
                verts += [x, r * cos(a), r * sin(a), n.x, n.y, n.z, Float(i) / Float(nx), Float(j) / Float(na), 1, 1, 1, 1]
            }
        }
        for i in 0..<nx { for j in 0..<na {
            let a = UInt32(i * (na + 1) + j), b = a + 1, c = a + UInt32(na + 1), d = c + 1
            idx += [a, c, b, b, c, d]
        } }
        return SimpleMesh(vb: device.makeBuffer(bytes: verts, length: verts.count * 4)!, ib: device.makeBuffer(bytes: idx, length: idx.count * 4)!, count: idx.count)
    }

    /// FACE: brows, `> <` / `— —` eyes, tongue and tears, drawn after the fur like the happy arcs.
    private func encodeFace(_ enc: MTLRenderCommandEncoder) {
        guard let head = headIndex, let bar = barMesh, let ball = ballMesh, let drop = dropMesh else { return }
        let hm = worldMatrix(head)
        var u = DrawU()
        u.roughness = 0.55; u.kind = 1
        enc.setFragmentTexture(white, index: 4)
        func draw(_ m: SimpleMesh, _ model: float4x4) {
            u.model = model; u.normalMat = model.inverse.transpose
            enc.setVertexBuffer(m.vb, offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: m.count, indexType: .uint32, indexBuffer: m.ib, indexBufferOffset: 0)
            lastTriangles += m.count / 3; lastDrawCalls += 1
        }
        func rz(_ a: Float) -> float4x4 { float4x4(simd_quatf(angle: a, axis: SIMD3(0, 0, 1))) }
        let dark = linearHex(0x1A1A1A)
        for (k, side) in eyeSides.enumerated() {
            let c = side.centre
            let inner: Float = c.x > 0 ? -1 : 1            // direction from this eye toward the face centre
            let base = hm * translation(c)
            u.baseColor = dark; u.baseColor.w = 1; u.clearcoat = 0; u.roughness = 0.55; u.kind = 1
            // brows (value per eye; L / R follow the eye node names)
            let bv = k == 0 ? browL : browR
            if abs(bv) > 0.02 || abs(browLift) > 0.02 {
                let tilt = -inner * bv * tn(4, 0.5)
                let y: Float = tn(0, 0.2) - browLift * 0.07 + (bv > 0 ? -0.004 * bv : 0.006 * -bv)
                let len = tn(3, 0.1) * min(1, max(abs(bv), abs(browLift)) * 4)
                draw(bar, base * translation(SIMD3(-inner * 0.004, y, tn(1, 0.125))) * rz(tilt) * scaling(SIMD3(len, tn(2, 0.026), 0.03)))
            }
            // flat closed eyes
            if lineEyes > 0.02 {
                draw(bar, base * translation(SIMD3(0, tn(6, -0.005), 0.1)) * scaling(SIMD3(tn(5, 0.125) * lineEyes, tn(2, 0.026), 0.03)))
            }
            // `> <` chevrons
            if squeeze > 0.02 {
                let ang: Float = 0.62
                let apex = SIMD3<Float>(inner * tn(8, 0.07), tn(6, -0.005), 0.1)
                for sgn in [Float(1), -1] {
                    let dir = SIMD2<Float>(-inner * cos(ang), sgn * sin(ang))
                    let half: Float = tn(7, 0.09) * squeeze
                    let ctr = apex + SIMD3(dir.x * half, dir.y * half, 0)
                    draw(bar, base * translation(ctr) * rz(atan2(dir.y, dir.x)) * scaling(SIMD3(half, tn(2, 0.026), 0.03)))
                }
            }
            // tears: a welling bead on the lower lid, then two drops sliding down the cheek
            if tear > 0.02 {
                u.baseColor = linearHex(0xCFEAFF); u.baseColor.w = 1; u.kind = 2; u.clearcoat = 1; u.roughness = 0.08
                let outer = -inner
                let well = min(1, tear * 2)
                draw(ball, base * translation(SIMD3(outer * tn(14, 0.07), tn(15, -0.15) - 0.01 * well, 0.11)) * scaling(SIMD3(0.036, 0.028, 0.028) * well))
                if tear > 0.45 {
                    let k2 = min(1, (tear - 0.45) / 0.4)
                    let clock = Float(ProcessInfo.processInfo.systemUptime)
                    for n in 0..<2 {
                        let ph = (clock * 0.9 + Float(n) * 0.5 + Float(k) * 0.17).truncatingRemainder(dividingBy: 1)
                        let yy = tn(15, -0.15) - 0.03 - ph * 0.3
                        let sz = (0.028 + 0.008 * (1 - ph)) * k2
                        let fade = 1 - max(0, (ph - 0.75) / 0.25)
                        draw(drop, base * translation(SIMD3(outer * tn(14, 0.07) * 1.1, yy, 0.11)) * rz(.pi / 2) * scaling(SIMD3(1.55, 1, 1) * sz * fade))
                    }
                }
            }
        }
        // tongue on the lower beak (only visible while the beak is open)
        if tongue > 0.02, let bi = beakLowerIndex {
            u.baseColor = linearHex(0xFF8FA3); u.baseColor.w = 1; u.kind = 1; u.clearcoat = 0; u.roughness = 0.45
            let cx = (beakLo.x + beakHi.x) * 0.5
            let p = SIMD3<Float>(cx + tn(13, 0), beakHi.y + tn(10, -0.11), beakHi.z + tn(11, 0.08))
            draw(ball, worldMatrix(bi) * translation(p) * scaling(SIMD3(tn(12, 0.1), tn(12, 0.1) * 0.35, tn(12, 0.1) * 1.3) * tongue))
        }
    }
    /// Lab-only tuning hook: FACE_TUNE=i:v,i:v overrides face offsets without a rebuild.
    private static let tuneOverrides: [Int: Float] = {
        var d: [Int: Float] = [:]
        for kv in (ProcessInfo.processInfo.environment["FACE_TUNE"] ?? "").split(separator: ",") {
            let p = kv.split(separator: ":"); if p.count == 2, let i = Int(p[0]), let v = Float(p[1]) { d[i] = v }
        }
        return d
    }()
    private func tn(_ i: Int, _ def: Float) -> Float { Self.tuneOverrides[i] ?? def }
    var tonguePos = SIMD3<Float>(0, 0.0, 0)

    /// Fur shell count for a part at the current `shellScale` (min 6, never above the authored count).
    private func scaledShells(_ n: Int) -> Int {
        guard shellScale < 1 else { return n }
        return min(n, max(6, Int((Float(n) * shellScale).rounded())))
    }

    /// Smallest shell scale that is visually indistinguishable from 1.0 at this render height (measured, see report).
    static func recommendedShellScale(pixelHeight: Int) -> Float {
        let px = Float(pixelHeight)
        if px >= 600 { return 1 }
        if px <= 240 { return 0.5 }
        return 0.5 + 0.5 * (px - 240) / 360
    }

    // MARK: transforms

    private func localMatrix(_ i: Int) -> float4x4 {
        let n = glb.nodes[i]
        let rest = translation(n.translation) * float4x4(n.rotation) * scaling(n.scale)
        guard let p = pose[n.name] else { return rest }
        if n.name == "flipper_L" || n.name == "flipper_R" {
            // wrapper (animator rotation) at the shoulder, model counter-rotated by the rest angle
            let side: Float = n.name == "flipper_L" ? 1 : -1
            return translation(p.position) * eulerXYZ(p.rotation) * scaling(p.scale) * eulerXYZ(SIMD3(0, 0, -side * Self.flipperRest))
        }
        if rootYawOffset != 0 && n.name == "root" {
            var r = p.rotation; r.y += rootYawOffset
            return translation(p.position) * eulerXYZ(r) * scaling(p.scale)
        }
        return translation(p.position) * eulerXYZ(p.rotation) * scaling(p.scale)
    }

    private func worldMatrix(_ i: Int) -> float4x4 {
        var m = localMatrix(i)
        var c = i
        while let p = parent[c] { m = localMatrix(p) * m; c = p }
        return m
    }

    /// Rest local transform of a node (for animators that work relative to rest).
    func restPose(_ name: String) -> NodePose? {
        guard let i = nodeIndex[name] else { return nil }
        let n = glb.nodes[i]
        // GLB nodes here carry translation only (no rotation/scale), checked at load in the report.
        return NodePose(position: n.translation, rotation: .zero, scale: n.scale)
    }

    // MARK: drawing

    func frameUniforms(viewProj: float4x4, camPos: SIMD3<Float>) -> FrameU {
        var f = FrameU()
        f.viewProj = viewProj
        f.camPos = SIMD4(camPos, 1)
        f.keyDir = SIMD4(normalize(SIMD3<Float>(2.5, 7, 6)), 0); f.keyCol = linearHex(0xfff6ec, 1.9)
        f.fillDir = SIMD4(normalize(SIMD3<Float>(-5, 3, 5)), 0); f.fillCol = linearHex(0xffffff, 0.6)
        f.rimDir = SIMD4(normalize(SIMD3<Float>(-2, 4.5, -6)), 0); f.rimCol = linearHex(0xffffff, 1.3)
        f.backDir = SIMD4(normalize(SIMD3<Float>(1, 3, -6)), 0); f.backCol = linearHex(0xffffff, 0.9)
        f.hemiSky = linearHex(0xffffff, 0.8); f.hemiGround = linearHex(0xdcd8d2, 0.8)
        f.envAmbient = SIMD4(envAmbient, envAmbient, envAmbient, envSpec)
        f.misc = SIMD4(mask ? 1 : 0, 0, 0, 0)
        return f
    }

    private func furPart(_ meshName: String) -> String? {
        switch meshName {
        case "body_mesh": return "body"
        case "flipper_L_mesh", "flipper_R_mesh": return "flipper"
        case "tail": return "tail"
        default: return nil
        }
    }

    /// Triangles drawn in the last encode (base + shells), for the report.
    private(set) var lastTriangles = 0
    private(set) var lastDrawCalls = 0

    private struct ShadowU {
        var viewProj = matrix_identity_float4x4
        var geom = SIMD4<Float>(0, 0, 1, 1)    // centre x, centre z, radius x, radius z
        var params = SIMD4<Float>(0, 0, 0, 0)  // x: alpha
    }

    private func encodeShadow(_ enc: MTLRenderCommandEncoder, viewProj: float4x4) {
        guard let ri = nodeIndex["root"] else { return }
        let rp = worldMatrix(ri).columns.3
        let lift = max(0, rp.y)
        let k = 1 / (1 + lift * 0.8)
        var u = ShadowU()
        u.viewProj = viewProj
        u.geom = SIMD4(rp.x, rp.z + 0.05, 0.95 * k, 0.6 * k)
        u.params = SIMD4(0.22 / (1 + lift * 2.5), 0, 0, 0)
        enc.setRenderPipelineState(shadowPipeline)
        enc.setDepthStencilState(noDepthState)
        enc.setCullMode(.none)
        enc.setVertexBytes(&u, length: MemoryLayout<ShadowU>.stride, index: 0)
        enc.setFragmentBytes(&u, length: MemoryLayout<ShadowU>.stride, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        lastTriangles += 2
        lastDrawCalls += 1
    }

    /// Gaze displacement of an eye part in head space: slides over the (spherical) face, so z follows the surface.
    private func gazeOffset(centre c: SIMD3<Float>, factor: Float) -> SIMD3<Float> {
        let g = SIMD2(max(-1, min(1, gaze.x)), max(-1, min(1, gaze.y)))
        let dx = g.x * 0.025 * factor, dy = g.y * 0.02 * factor
        let hc: Float = 0.55  // head sphere centre (head space y), face radius from the eye centre itself
        let R2 = c.x * c.x + (c.y - hc) * (c.y - hc) + c.z * c.z
        let x = c.x + dx, y = c.y + dy - hc
        let z2 = R2 - x * x - y * y
        return SIMD3(dx, dy, z2 > 0 ? sqrt(z2) - c.z : 0)
    }

    // MARK: sprites

    struct SpriteInst {
        var posSize = SIMD4<Float>()
        var uvRect = SIMD4<Float>()
        var tint = SIMD4<Float>()
        var rotAspect = SIMD4<Float>()
    }

    /// Model-space position (penguin root at the origin when at rest) of a point given in a node's local space, with the
    /// current pose applied. Used by the effects overlay to stick props to the penguin. nil when the node is missing.
    func worldPoint(node: String, local: SIMD3<Float>) -> SIMD3<Float>? {
        guard let i = nodeIndex[node] else { return nil }
        let p = worldMatrix(i) * SIMD4(local, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    /// Model-space centre of an eye (0 = the penguin's left eye (+x), 1 = right) with the current pose applied.
    func eyeWorldPoint(side: Int) -> SIMD3<Float>? {
        guard let head = headIndex, eyeSides.indices.contains(side) else { return nil }
        let c = eyeSides[side].centre
        let p = worldMatrix(head) * SIMD4(c, 1)
        return SIMD3(p.x, p.y, p.z)
    }

    func debugAnchors() -> String { "root \(anchorPoint(.root)) head \(anchorPoint(.head))" }

    /// World position of a sprite anchor with the current pose applied.
    private func anchorPoint(_ a: SpriteAnchor) -> SIMD3<Float> {
        switch a {
        case .world: return .zero
        case .root:
            guard let ri = nodeIndex["root"] else { return .zero }
            let p = worldMatrix(ri).columns.3; return SIMD3(p.x, p.y, p.z)
        case .head:
            guard let hi = nodeIndex["head"] else { return SIMD3(0, 1.75, 0.35) }
            let p = worldMatrix(hi) * SIMD4<Float>(0, 0.4, 0.35, 1); return SIMD3(p.x, p.y, p.z)   // head-local (0, .4, .35): (0, 1.75, 0.35) at rest
        }
    }

    /// One instanced draw for all sprites of a group (behind = before the penguin, front = after the fur), back to front.
    private func encodeSprites(_ enc: MTLRenderCommandEncoder, viewProj: float4x4, camPos: SIMD3<Float>, front: Bool) {
        var items: [(dist: Float, inst: SpriteInst)] = []
        let anchors: [SIMD3<Float>] = [anchorPoint(.root), anchorPoint(.head), .zero]
        for s in sprites where s.front == front && s.alpha > 0.003 && s.size > 0 {
            let a: SIMD3<Float> = s.anchor == .root ? anchors[0] : s.anchor == .head ? anchors[1] : anchors[2]
            let p = a + SIMD3(Float(s.x), Float(s.y), Float(s.z))
            let uv = SpriteAtlas.cell(for: s.kind)
            var i = SpriteInst()
            i.posSize = SIMD4(p, Float(s.size))
            i.uvRect = SIMD4(uv.u0, uv.v0, uv.u1, uv.v1)
            i.tint = SIMD4(Float(s.tint.x), Float(s.tint.y), Float(s.tint.z), Float(min(1, max(0, s.alpha))))
            i.rotAspect = SIMD4(Float(cos(s.rotation)), Float(sin(s.rotation)), Float(SpriteAtlas.aspect(for: s.kind)), s.flipX ? -1 : 1)
            items.append((simd_length(p - camPos), i))
            if items.count >= Self.maxSprites { break }
        }
        guard !items.isEmpty else { return }
        items.sort { $0.dist > $1.dist }
        let cap = Self.maxSprites
        if items.count > cap { items = Array(items.suffix(cap)) }
        let buf = spriteBufs[spriteRing % spriteBufs.count]; spriteRing += 1
        let ptr = buf.contents().bindMemory(to: SpriteInst.self, capacity: cap)
        for (n, it) in items.enumerated() { ptr[n] = it.inst }
        struct SpriteU { var viewProj: float4x4; var camPos: SIMD4<Float> }
        var u = SpriteU(viewProj: viewProj, camPos: SIMD4(camPos, 1))
        enc.setRenderPipelineState(spritePipeline)
        enc.setDepthStencilState(noDepthState)
        enc.setCullMode(.none)
        enc.setVertexBytes(&u, length: MemoryLayout<SpriteU>.stride, index: 0)
        enc.setVertexBuffer(buf, offset: 0, index: 1)
        enc.setFragmentTexture(spriteAtlas, index: 0)
        enc.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: items.count)
        lastTriangles += 2 * items.count
        lastDrawCalls += 1
    }

    func encode(_ enc: MTLRenderCommandEncoder, viewProj: float4x4, camPos: SIMD3<Float>) {
        lastTriangles = 0
        lastDrawCalls = 0
        if shadow { encodeShadow(enc, viewProj: viewProj) }
        if !sprites.isEmpty { encodeSprites(enc, viewProj: viewProj, camPos: camPos, front: false) }
        enc.setRenderPipelineState(pipeline)
        enc.setDepthStencilState(depthState)
        enc.setCullMode(.none)
        enc.setFrontFacing(.counterClockwise)  // glTF winding
        var f = frameUniforms(viewProj: viewProj, camPos: camPos)
        enc.setVertexBytes(&f, length: MemoryLayout<FrameU>.stride, index: 1)
        enc.setFragmentBytes(&f, length: MemoryLayout<FrameU>.stride, index: 1)
        enc.setVertexTexture(lengthMap, index: 0)
        enc.setVertexTexture(flowMap, index: 1)
        enc.setFragmentTexture(lengthMap, index: 0)
        enc.setFragmentTexture(flowMap, index: 1)
        enc.setFragmentTexture(strands, index: 2)
        enc.setFragmentTexture(clumps, index: 3)

        let fur = params["fur"] as! [String: Any]
        let ls = params["lighting_style"] as! [String: Any]
        func d(_ o: [String: Any], _ k: String, _ def: Float) -> Float { (o[k] as? Double).map(Float.init) ?? def }

        // head bend matrix (body space): head local * T(-pivot)
        var headM = matrix_identity_float4x4
        if let hi = nodeIndex["head"] { headM = localMatrix(hi) * translation(-Self.neckPivot) }

        var shellDraws: [(Int, DrawU, Int)] = []
        for (ni, node) in glb.nodes.enumerated() {
            guard let mi = node.mesh else { continue }
            let mesh = glb.meshes[mi]
            let mat = glb.materials[mesh.material]
            var model = worldMatrix(ni)
            if eyeNodeSet.contains(ni), let head = headIndex, let rest = eyeRestMatrix[ni] {
                if eyeOpen <= 0.02 { continue }
                let side = eyeSides.first { $0.nodes.contains(ni) }!
                let c = side.centre
                let isEye = ni == side.nodes[0]
                let off = gazeOffset(centre: c, factor: isEye ? 1 : 0.6)
                // socket at c: model = head * T(c) * [gaze offset, blink scale] * T(-c) * rest
                model = worldMatrix(head) * translation(c) * translation(off + SIMD3(0, -0.03 * lidDroop, 0)) * scaling(SIMD3(1, eyeOpen * (1 - 0.5 * lidDroop), 1)) * translation(-c) * rest
            }
            var u = DrawU()
            u.model = model
            u.normalMat = model.inverse.transpose
            u.baseColor = mat.baseColor
            u.roughness = mat.roughness
            u.clearcoat = mat.clearcoat
            u.pad2 = furPink
            u.blush = blush
            u.tintCol = furTint
            if let img = mat.textureImage, let t = albedo[img] {
                u.hasMap = 1
                enc.setFragmentTexture(t, index: 4)
            } else {
                enc.setFragmentTexture(white, index: 4)
            }
            switch mat.name {
            case "eye": u.kind = 2
            case "eye_highlight": u.kind = 3
            default: u.kind = 1
            }
            var shells = 0
            if let part = furPart(mesh.name), let pc = fur[part] as? [String: Any] {
                u.kind = 0
                u.furLength = d(fur, "length", 0.07); u.inset = d(fur, "inset", 0)
                shells = scaledShells(Int(d(pc, "shells", 16)))
                u.shellCount = Float(shells)
                u.strandScale = d(pc, "strandScale", 1); u.gravity = d(pc, "gravity", 0); u.comb = d(pc, "comb", 0); u.clump = d(pc, "clump", 0)
                u.rootShade = d(ls, "rootShade", 0.6); u.tipLift = d(ls, "tipLift", 0); u.tipGrey = d(ls, "tipGrey", 0)
                u.specular = d(ls, "specular", 1); u.roughness = d(ls, "roughness", 0.9)
                u.flowAlign = d(fur, "flowAlign", 1)
                if let cd = pc["comb_dir"] as? [Double] { u.combDir = SIMD4(normalize(SIMD3(Float(cd[0]), Float(cd[1]), Float(cd[2]))), 0) }
                u.seatGravity = d(fur, "seat_gravity", 1)
                if let sy = fur["seat_y"] as? [Double] { u.seatY = SIMD4(Float(sy[0]), Float(sy[1]), 0, 0) }
                u.seatFloor = d(fur, "seat_floor", -1000); u.fragLenCut = d(fur, "frag_len_cut", 0); u.partDark = d(fur, "part_dark", 0.3)
                u.bareLift = d(fur, "bare_lift", 1); u.ivoryScale = d(fur, "ivory_scale", 1); u.ivoryWarm = d(fur, "ivory_warm", 0)
                u.hasMaps = part == "body" ? 1 : 0
                if part == "body" { let c = 1 - max(0, min(1, eyeOpen)); let t = max(0, min(1, (c - 0.4) / 0.45)); u.pad1 = t * t * (3 - 2 * t) }
                u.useVColor = mesh.hasColor ? 1 : 0
                if part == "body" && bend { u.headRange = SIMD4(Self.neckRange.x, Self.neckRange.y, 0, 0); u.headMatrix = headM }
                if mat.textureImage == nil && mesh.name != "tail" { u.baseColor = SIMD4(1, 1, 1, 1) }
            }
            enc.setVertexBuffer(vbufs[mi], offset: 0, index: 0)
            enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indices.count, indexType: .uint32, indexBuffer: ibufs[mi], indexBufferOffset: 0)
            lastTriangles += mesh.indices.count / 3
            lastDrawCalls += 1
            if shells > 0 {
                var su = u
                su.isShell = 1
                shellDraws.append((mi, su, shells))
            }
        }
        // shells after all opaque base geometry (three: renderOrder 1)
        for (mi, var su, shells) in shellDraws {
            let mesh = glb.meshes[mi]
            if su.hasMap != 0, let img = glb.materials[mesh.material].textureImage, let t = albedo[img] {
                enc.setFragmentTexture(t, index: 4)
            } else {
                enc.setFragmentTexture(white, index: 4)
            }
            enc.setVertexBuffer(vbufs[mi], offset: 0, index: 0)
            enc.setVertexBytes(&su, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.setFragmentBytes(&su, length: MemoryLayout<DrawU>.stride, index: 2)
            enc.drawIndexedPrimitives(type: .triangle, indexCount: mesh.indices.count, indexType: .uint32, indexBuffer: ibufs[mi],
                                      indexBufferOffset: 0, instanceCount: shells)
            lastTriangles += mesh.indices.count / 3 * shells
            lastDrawCalls += 1
        }
        // happy arcs (after fur so they never sit under shells)
        if happyEyes > 0.02, let head = headIndex, arcIndexCount > 0 {
            var u = DrawU()
            u.baseColor = linearHex(0x1A1A1A); u.baseColor.w = 1
            u.roughness = 0.5; u.kind = 1
            enc.setFragmentTexture(white, index: 4)
            enc.setVertexBuffer(arcVB, offset: 0, index: 0)
            for side in eyeSides {
                u.model = worldMatrix(head) * translation(side.centre) * translation(SIMD3(0, -0.032, 0.063)) * scaling(SIMD3(repeating: happyEyes))
                u.normalMat = u.model.inverse.transpose
                enc.setVertexBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
                enc.setFragmentBytes(&u, length: MemoryLayout<DrawU>.stride, index: 2)
                enc.drawIndexedPrimitives(type: .triangle, indexCount: arcIndexCount, indexType: .uint32, indexBuffer: arcIB, indexBufferOffset: 0)
                lastTriangles += arcIndexCount / 3
                lastDrawCalls += 1
            }
        }
        encodeFace(enc)
        // OUTFIT 3D: worn accessories, skinned to the same node matrices as the fur body (depth tested against the fur)
        if !outfit.isEmpty, let o = outfitRenderer, let bi = nodeIndex["body_mesh"] {
            o.encode(enc, frame: f, body: worldMatrix(bi), headMatrix: headM, wear: outfit, motion: outfitMotion)
            lastTriangles += o.lastTriangles
            lastDrawCalls += o.lastDrawCalls
        }
        if !sprites.isEmpty { encodeSprites(enc, viewProj: viewProj, camPos: camPos, front: true) }
    }
}

// MARK: - camera presets (same as the app's Stage)

enum PenguinView: String, CaseIterable {
    case front, threeQuarter, side, back
    var degrees: Float { switch self { case .front: 0; case .threeQuarter: -30; case .side: 90; case .back: 180 } }

    func camera(aspect: Float, distance: Float = 8.8, fov: Float? = nil) -> (viewProj: float4x4, eye: SIMD3<Float>) {
        let target = SIMD3<Float>(0, 1.22, 0)
        let a = degrees * .pi / 180
        let eye = SIMD3<Float>(target.x + sin(a) * distance, target.y + 0.55, target.z + cos(a) * distance)
        let proj = perspective(fovyDeg: fov ?? (aspect < 0.8 ? 44 : 30), aspect: aspect, near: 0.1, far: 100)
        return (proj * lookAt(eye: eye, target: target), eye)
    }
}
