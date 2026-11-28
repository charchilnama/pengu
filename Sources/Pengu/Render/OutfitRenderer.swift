import Foundation
import Metal
import simd

// OutfitRenderer: draws the worn 3D accessories (OutfitMeshes) in the penguin's own render pass. Each item is uploaded once
// into static vertex / index buffers; per frame only matrices change (the fur body's world matrix, its neck-bend matrix,
// a tiny sway matrix per moving part). Shader: vs_outfit / fs_outfit in PenguinShaders.metal.

/// One worn item as the renderer sees it (the wardrobe logic lives in Effects/Outfit; this file knows no UI).
struct OutfitWear: Equatable {
    var id: String
    /// 1 = fully worn, 0 = hidden (scene rules): the item shrinks toward its anchor and dithers out over this value.
    var fade: Float = 1
}

/// Live secondary motion (radians) and the beat glow, set by the outfit logic every frame.
struct OutfitSwayState: Equatable {
    var pom = SIMD2<Float>(0, 0)       // z, x sway of pom-poms (beanie, party hat ball)
    var streamer = SIMD2<Float>(0, 0)  // party hat streamers
    var tail: Float = 0                // scarf tail A, about its knot
    var tail2: Float = 0               // scarf tail B
    var tie: Float = 0                 // bow tie wobble
    var glow: Float = 0.3              // headphone cup glow 0...1
    var time: Float = 0
}

final class OutfitRenderer {
    private struct GPUPart {
        var vb: MTLBuffer, ib: MTLBuffer
        var count: Int
        var pass: OPass
        var sway: OSway
        var pivot: SIMD3<Float>
    }
    private struct GPUItem { var parts: [GPUPart]; var anchor: SIMD3<Float> }

    private struct ODraw {
        var item = matrix_identity_float4x4
        var model = matrix_identity_float4x4
        var normalMat = matrix_identity_float4x4
        var headMatrix = matrix_identity_float4x4
        var fx = SIMD4<Float>(1, 0, 0, 1)
        var anchor = SIMD4<Float>(0, 0, 0, 0)
    }

    private let device: MTLDevice
    private let opaque: MTLRenderPipelineState
    private let glass: MTLRenderPipelineState
    private let depthWrite: MTLDepthStencilState
    private let depthTest: MTLDepthStencilState
    private var items: [String: GPUItem] = [:]
    private var missing: Set<String> = []
    private(set) var lastTriangles = 0
    private(set) var lastDrawCalls = 0

    init(device: MTLDevice, library: MTLLibrary, colorFormat: MTLPixelFormat, sampleCount: Int) throws {
        self.device = device
        let vd = MTLVertexDescriptor()
        let fmts: [MTLVertexFormat] = [.float3, .float3, .float2, .float4, .float4, .float4]
        let offs = [0, 12, 24, 32, 48, 64]
        for i in 0..<6 { vd.attributes[i].format = fmts[i]; vd.attributes[i].offset = offs[i]; vd.attributes[i].bufferIndex = 0 }
        vd.layouts[0].stride = OMesh.floatsPerVertex * 4
        func pipe(blend: Bool) throws -> MTLRenderPipelineState {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: "vs_outfit")
            d.fragmentFunction = library.makeFunction(name: "fs_outfit")
            d.vertexDescriptor = vd
            let c = d.colorAttachments[0]!
            c.pixelFormat = colorFormat
            if blend {
                c.isBlendingEnabled = true
                c.sourceRGBBlendFactor = .one; c.destinationRGBBlendFactor = .oneMinusSourceAlpha
                c.sourceAlphaBlendFactor = .one; c.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            }
            d.depthAttachmentPixelFormat = .depth32Float
            d.rasterSampleCount = sampleCount
            return try device.makeRenderPipelineState(descriptor: d)
        }
        opaque = try pipe(blend: false)
        glass = try pipe(blend: true)
        let dw = MTLDepthStencilDescriptor(); dw.depthCompareFunction = .less; dw.isDepthWriteEnabled = true
        let dt = MTLDepthStencilDescriptor(); dt.depthCompareFunction = .less; dt.isDepthWriteEnabled = false
        depthWrite = device.makeDepthStencilState(descriptor: dw)!
        depthTest = device.makeDepthStencilState(descriptor: dt)!
    }

    /// Builds (once) and uploads an item. nil for unknown ids.
    private func item(_ id: String) -> GPUItem? {
        if let i = items[id] { return i }
        if missing.contains(id) { return nil }
        guard let model = OutfitMeshes.build(id) else { missing.insert(id); return nil }
        var parts: [GPUPart] = []
        for p in model.parts where !p.mesh.isEmpty {
            let f = p.mesh.gpuFloats
            guard let vb = device.makeBuffer(bytes: f, length: f.count * 4, options: .storageModeShared),
                  let ib = device.makeBuffer(bytes: p.mesh.idx, length: p.mesh.idx.count * 4, options: .storageModeShared) else { continue }
            parts.append(GPUPart(vb: vb, ib: ib, count: p.mesh.idx.count, pass: p.pass, sway: p.sway, pivot: p.pivot))
        }
        let g = GPUItem(parts: parts, anchor: model.anchor)
        items[id] = g
        return g
    }

    /// Rest-space sway transform of a moving part.
    static func swayMatrix(_ s: OSway, pivot: SIMD3<Float>, _ m: OutfitSwayState) -> float4x4 {
        func rot(_ z: Float, _ x: Float) -> float4x4 {
            if z == 0 && x == 0 { return matrix_identity_float4x4 }
            return translation(pivot) * float4x4(simd_quatf(angle: z, axis: SIMD3(0, 0, 1))) * float4x4(simd_quatf(angle: x, axis: SIMD3(1, 0, 0))) * translation(-pivot)
        }
        switch s {
        case .none: return matrix_identity_float4x4
        case .pom: return rot(m.pom.x, m.pom.y)
        case .streamer: return rot(m.streamer.x, m.streamer.y)
        case .tailA: return rot(m.tail, 0)
        case .tailB: return rot(m.tail2, 0)
        case .tie: return rot(m.tie, 0)
        }
    }

    func encode(_ enc: MTLRenderCommandEncoder, frame: FrameU, body: float4x4, headMatrix: float4x4, wear: [OutfitWear], motion: OutfitSwayState) {
        lastTriangles = 0; lastDrawCalls = 0
        var f = frame
        var base = ODraw()
        base.model = body
        base.normalMat = body.inverse.transpose
        base.headMatrix = headMatrix
        enc.setCullMode(.none)
        enc.setFrontFacing(.counterClockwise)
        enc.setVertexBytes(&f, length: MemoryLayout<FrameU>.stride, index: 1)
        enc.setFragmentBytes(&f, length: MemoryLayout<FrameU>.stride, index: 1)
        for pass in [OPass.opaque, .glass] {
            enc.setRenderPipelineState(pass == .opaque ? opaque : glass)
            enc.setDepthStencilState(pass == .opaque ? depthWrite : depthTest)
            for w in wear where w.fade > 0.004 {
                guard let it = item(w.id) else { continue }
                var u = base
                u.fx = SIMD4(w.fade, motion.glow, motion.time, 0.55 + 0.45 * w.fade)
                u.anchor = SIMD4(it.anchor, 0)
                for p in it.parts where p.pass == pass {
                    u.item = Self.swayMatrix(p.sway, pivot: p.pivot, motion)
                    enc.setVertexBuffer(p.vb, offset: 0, index: 0)
                    enc.setVertexBytes(&u, length: MemoryLayout<ODraw>.stride, index: 2)
                    enc.setFragmentBytes(&u, length: MemoryLayout<ODraw>.stride, index: 2)
                    enc.drawIndexedPrimitives(type: .triangle, indexCount: p.count, indexType: .uint32, indexBuffer: p.ib, indexBufferOffset: 0)
                    lastTriangles += p.count / 3
                    lastDrawCalls += 1
                }
            }
        }
    }
}
