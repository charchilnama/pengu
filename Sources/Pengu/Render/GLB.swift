import Foundation
import simd

/// Minimal glTF 2.0 binary (.glb) reader: just what the penguin model uses
/// (float/uint16/uint32 accessors, node TRS hierarchy, materials with base colour,
/// one embedded PNG texture). No dependencies.
struct GLBMesh {
    var name: String
    var vertices: [Float]      // interleaved: pos3 normal3 uv2 color4 = 12 floats
    var indices: [UInt32]
    var material: Int
    var hasUV: Bool
    var hasColor: Bool
}

struct GLBMaterial {
    var name: String
    var baseColor: SIMD4<Float>
    var textureImage: Int?     // image index
    var roughness: Float
    var clearcoat: Float
}

struct GLBNode {
    var name: String
    var mesh: Int?
    var children: [Int]
    var translation = SIMD3<Float>(0, 0, 0)
    var rotation = simd_quatf(ix: 0, iy: 0, iz: 0, r: 1)
    var scale = SIMD3<Float>(1, 1, 1)
}

struct GLB {
    var meshes: [GLBMesh] = []
    var materials: [GLBMaterial] = []
    var nodes: [GLBNode] = []
    var images: [Data] = []
    var sceneRoots: [Int] = []

    enum Err: Error { case format(String) }

    init(data: Data) throws {
        func u32(_ o: Int) -> UInt32 { data.subdata(in: o..<o + 4).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } }
        guard u32(0) == 0x46546C67 else { throw Err.format("not a glb") }
        let jsonLen = Int(u32(12))
        let json = try JSONSerialization.jsonObject(with: data.subdata(in: 20..<20 + jsonLen)) as! [String: Any]
        let binStart = 20 + jsonLen + 8
        let binLen = Int(u32(20 + jsonLen))
        let bin = data.subdata(in: binStart..<binStart + binLen)

        let views = json["bufferViews"] as! [[String: Any]]
        let accessors = json["accessors"] as! [[String: Any]]

        func viewData(_ vi: Int) -> (Data, Int) {
            let v = views[vi]
            let off = v["byteOffset"] as? Int ?? 0
            let len = v["byteLength"] as! Int
            return (bin.subdata(in: off..<off + len), v["byteStride"] as? Int ?? 0)
        }
        func comps(_ t: String) -> Int { ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16][t]! }

        /// Reads an accessor as floats (normalised integer types mapped to 0...1).
        func floats(_ ai: Int) -> (values: [Float], comps: Int, count: Int) {
            let a = accessors[ai]
            let count = a["count"] as! Int
            let n = comps(a["type"] as! String)
            let ct = a["componentType"] as! Int
            let (d, strideIn) = viewData(a["bufferView"] as! Int)
            let aoff = a["byteOffset"] as? Int ?? 0
            let csize = [5126: 4, 5123: 2, 5125: 4, 5121: 1][ct]!
            let stride = strideIn > 0 ? strideIn : csize * n
            var out = [Float](repeating: 0, count: count * n)
            d.withUnsafeBytes { raw in
                for i in 0..<count {
                    for c in 0..<n {
                        let o = aoff + i * stride + c * csize
                        switch ct {
                        case 5126: out[i * n + c] = raw.loadUnaligned(fromByteOffset: o, as: Float.self)
                        case 5123: out[i * n + c] = Float(raw.loadUnaligned(fromByteOffset: o, as: UInt16.self)) / 65535
                        case 5121: out[i * n + c] = Float(raw.load(fromByteOffset: o, as: UInt8.self)) / 255
                        default: out[i * n + c] = Float(raw.loadUnaligned(fromByteOffset: o, as: UInt32.self))
                        }
                    }
                }
            }
            return (out, n, count)
        }
        func indices(_ ai: Int) -> [UInt32] {
            let a = accessors[ai]
            let count = a["count"] as! Int
            let ct = a["componentType"] as! Int
            let (d, _) = viewData(a["bufferView"] as! Int)
            let aoff = a["byteOffset"] as? Int ?? 0
            return d.withUnsafeBytes { raw in
                (0..<count).map { i -> UInt32 in
                    switch ct {
                    case 5123: return UInt32(raw.loadUnaligned(fromByteOffset: aoff + i * 2, as: UInt16.self))
                    case 5121: return UInt32(raw.load(fromByteOffset: aoff + i, as: UInt8.self))
                    default: return raw.loadUnaligned(fromByteOffset: aoff + i * 4, as: UInt32.self)
                    }
                }
            }
        }

        for m in json["meshes"] as! [[String: Any]] {
            let prim = (m["primitives"] as! [[String: Any]])[0]
            let attrs = prim["attributes"] as! [String: Int]
            let pos = floats(attrs["POSITION"]!)
            let nor = floats(attrs["NORMAL"]!)
            let uv = attrs["TEXCOORD_0"].map { floats($0) }
            let col = attrs["COLOR_0"].map { floats($0) }
            var v = [Float](repeating: 0, count: pos.count * 12)
            for i in 0..<pos.count {
                let b = i * 12
                v[b] = pos.values[i * 3]; v[b + 1] = pos.values[i * 3 + 1]; v[b + 2] = pos.values[i * 3 + 2]
                v[b + 3] = nor.values[i * 3]; v[b + 4] = nor.values[i * 3 + 1]; v[b + 5] = nor.values[i * 3 + 2]
                if let uv { v[b + 6] = uv.values[i * 2]; v[b + 7] = uv.values[i * 2 + 1] }
                if let col {
                    for c in 0..<4 { v[b + 8 + c] = c < col.comps ? col.values[i * col.comps + c] : 1 }
                } else {
                    v[b + 8] = 1; v[b + 9] = 1; v[b + 10] = 1; v[b + 11] = 1
                }
            }
            meshes.append(GLBMesh(name: m["name"] as? String ?? "", vertices: v, indices: indices(prim["indices"] as! Int),
                                  material: prim["material"] as? Int ?? 0, hasUV: uv != nil, hasColor: col != nil))
        }

        let textures = json["textures"] as? [[String: Any]] ?? []
        for m in json["materials"] as? [[String: Any]] ?? [] {
            let pbr = m["pbrMetallicRoughness"] as? [String: Any] ?? [:]
            let bc = (pbr["baseColorFactor"] as? [Double])?.map(Float.init) ?? [1, 1, 1, 1]
            var img: Int? = nil
            if let t = pbr["baseColorTexture"] as? [String: Any], let ti = t["index"] as? Int {
                img = textures[ti]["source"] as? Int
            }
            let ext = m["extensions"] as? [String: Any]
            let cc = (ext?["KHR_materials_clearcoat"] as? [String: Any])?["clearcoatFactor"] as? Double ?? 0
            materials.append(GLBMaterial(name: m["name"] as? String ?? "", baseColor: SIMD4(bc[0], bc[1], bc[2], bc[3]),
                                         textureImage: img, roughness: Float(pbr["roughnessFactor"] as? Double ?? 1),
                                         clearcoat: Float(cc)))
        }
        for im in json["images"] as? [[String: Any]] ?? [] {
            images.append(viewData(im["bufferView"] as! Int).0)
        }
        for n in json["nodes"] as! [[String: Any]] {
            var node = GLBNode(name: n["name"] as? String ?? "", mesh: n["mesh"] as? Int, children: n["children"] as? [Int] ?? [])
            if let t = n["translation"] as? [Double] { node.translation = SIMD3(Float(t[0]), Float(t[1]), Float(t[2])) }
            if let r = n["rotation"] as? [Double] { node.rotation = simd_quatf(ix: Float(r[0]), iy: Float(r[1]), iz: Float(r[2]), r: Float(r[3])) }
            if let s = n["scale"] as? [Double] { node.scale = SIMD3(Float(s[0]), Float(s[1]), Float(s[2])) }
            if n["matrix"] != nil { throw Err.format("node matrix not supported") }
            nodes.append(node)
        }
        let scenes = json["scenes"] as! [[String: Any]]
        sceneRoots = scenes[json["scene"] as? Int ?? 0]["nodes"] as! [Int]
    }
}
