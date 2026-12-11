// Đọc file .glb / .gltf thành cảnh SceneKit (để xem trước và mở xem 3D).
// Hỗ trợ: mesh, node, vật liệu PBR + texture (PNG/JPEG/WebP), màu đỉnh,
// nén EXT_meshopt_compression, KHR_mesh_quantization, KHR_texture_transform.
// Chưa hỗ trợ: Draco, hoạt ảnh (hiện ở tư thế gốc).

import Foundation
import SceneKit
import AppKit
import simd

struct GLTFError: LocalizedError {
    let msg: String
    var errorDescription: String? { msg }
}

final class GLTFLoader {
    struct Stats { var points = 0; var triangles = 0; var vertices = 0; var meshes = 0; var textures = 0; var extensions: [String] = [] }

    let json: [String: Any]
    private var buffers: [Int: [UInt8]] = [:]
    private var viewCache: [Int: [UInt8]] = [:]
    private var imageCache: [Int: NSImage] = [:]
    private var materialCache: [Int: SCNMaterial] = [:]
    private let bin: [UInt8]?
    private let baseURL: URL?
    var stats = Stats()

    init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        baseURL = url.deletingLastPathComponent()
        if data.count >= 20, data.prefix(4) == Data("glTF".utf8) {
            var off = 12
            var j: [String: Any]?
            var b: [UInt8]?
            while off + 8 <= data.count {
                let len = Int(data.le32(off)), type = data.le32(off + 4)
                let start = off + 8
                guard start + len <= data.count else { break }
                if type == 0x4E4F534A { j = try JSONSerialization.jsonObject(with: data.subdata(in: start..<start + len)) as? [String: Any] }
                else if type == 0x004E4942 { b = [UInt8](data.subdata(in: start..<start + len)) }
                off = start + ((len + 3) & ~3)
            }
            guard let j else { throw GLTFError(msg: "File GLB hỏng (không có phần JSON)") }
            json = j; bin = b
        } else {
            guard let j = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw GLTFError(msg: "Không đọc được JSON của file glTF")
            }
            json = j; bin = nil
        }
        stats.extensions = json["extensionsUsed"] as? [String] ?? []
        if let req = json["extensionsRequired"] as? [String], req.contains("KHR_draco_mesh_compression") {
            throw GLTFError(msg: "File nén Draco, chưa hỗ trợ xem trước")
        }
    }

    private var arrCache: [String: [[String: Any]]] = [:]
    /// Mảng JSON cấp cao nhất (cache lại: ép kiểu NSArray → Swift mỗi lần gọi rất chậm với file nhiều mesh)
    private func arr(_ k: String) -> [[String: Any]] {
        if let a = arrCache[k] { return a }
        let a = json[k] as? [[String: Any]] ?? []
        arrCache[k] = a
        return a
    }

    // MARK: buffers

    private func buffer(_ i: Int) throws -> [UInt8] {
        if let b = buffers[i] { return b }
        let bs = arr("buffers")
        guard i < bs.count else { throw GLTFError(msg: "Thiếu buffer \(i)") }
        var out: [UInt8]
        if let uri = bs[i]["uri"] as? String {
            out = try loadURI(uri)
        } else if let bin {
            out = bin
        } else {
            // buffer giả của meshopt (fallback, không có dữ liệu thật)
            out = []
        }
        buffers[i] = out
        return out
    }

    private func loadURI(_ uri: String) throws -> [UInt8] {
        if uri.hasPrefix("data:") {
            guard let comma = uri.firstIndex(of: ","), let d = Data(base64Encoded: String(uri[uri.index(after: comma)...])) else {
                throw GLTFError(msg: "data URI lỗi")
            }
            return [UInt8](d)
        }
        let path = uri.removingPercentEncoding ?? uri
        guard let base = baseURL else { throw GLTFError(msg: "Không tìm thấy \(path)") }
        do { return [UInt8](try Data(contentsOf: base.appendingPathComponent(path), options: .mappedIfSafe)) }
        catch { throw GLTFError(msg: "Không mở được file đi kèm: \(path)") }
    }

    private func bufferView(_ i: Int) throws -> [UInt8] {
        if let v = viewCache[i] { return v }
        let views = arr("bufferViews")
        guard i < views.count else { throw GLTFError(msg: "Thiếu bufferView \(i)") }
        let v = views[i]
        var out: [UInt8]
        if let ext = (v["extensions"] as? [String: Any])?["EXT_meshopt_compression"] as? [String: Any] ??
                     (v["extensions"] as? [String: Any])?["KHR_meshopt_compression"] as? [String: Any] {
            let b = try buffer(ext["buffer"] as? Int ?? 0)
            let off = ext["byteOffset"] as? Int ?? 0, len = ext["byteLength"] as? Int ?? 0
            guard off + len <= b.count else { throw GLTFError(msg: "meshopt vượt buffer") }
            out = try Meshopt.decode(mode: ext["mode"] as? String ?? "ATTRIBUTES",
                                     filter: ext["filter"] as? String,
                                     count: ext["count"] as? Int ?? 0,
                                     stride: ext["byteStride"] as? Int ?? 0,
                                     source: Array(b[off..<off + len]))
        } else {
            let b = try buffer(v["buffer"] as? Int ?? 0)
            let off = v["byteOffset"] as? Int ?? 0, len = v["byteLength"] as? Int ?? 0
            guard off + len <= b.count else { throw GLTFError(msg: "bufferView vượt buffer") }
            out = Array(b[off..<off + len])
        }
        viewCache[i] = out
        return out
    }

    // MARK: accessors → mảng Float

    private static func comps(_ t: String) -> Int {
        ["SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT2": 4, "MAT3": 9, "MAT4": 16][t] ?? 1
    }
    private static func size(_ ct: Int) -> Int { [5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4][ct] ?? 4 }

    /// Đọc accessor thành Float (đã chuẩn hoá nếu normalized). Trả về (dữ liệu, số thành phần)
    func floats(_ index: Int) throws -> ([Float], Int) {
        let acc = arr("accessors")
        guard index < acc.count else { throw GLTFError(msg: "Thiếu accessor \(index)") }
        let a = acc[index]
        let count = a["count"] as? Int ?? 0
        let nc = Self.comps(a["type"] as? String ?? "SCALAR")
        let ct = a["componentType"] as? Int ?? 5126
        let norm = a["normalized"] as? Bool ?? false
        let cs = Self.size(ct)
        var out = [Float](repeating: 0, count: count * nc)
        if let bvi = a["bufferView"] as? Int {
            let view = try bufferView(bvi)
            let stride = (arr("bufferViews")[bvi]["byteStride"] as? Int) ?? (cs * nc)
            let off = a["byteOffset"] as? Int ?? 0
            guard count == 0 || off + (count - 1) * stride + cs * nc <= view.count else { throw GLTFError(msg: "accessor vượt dữ liệu") }
            view.withUnsafeBytes { raw in
                for e in 0..<count {
                    let p = off + e * stride
                    for c in 0..<nc {
                        let q = p + c * cs
                        let v: Float
                        switch ct {
                        case 5126: v = raw.loadUnaligned(fromByteOffset: q, as: Float.self)
                        case 5120: let x = raw.load(fromByteOffset: q, as: Int8.self); v = norm ? max(Float(x) / 127, -1) : Float(x)
                        case 5121: let x = raw.load(fromByteOffset: q, as: UInt8.self); v = norm ? Float(x) / 255 : Float(x)
                        case 5122: let x = raw.loadUnaligned(fromByteOffset: q, as: Int16.self); v = norm ? max(Float(x) / 32767, -1) : Float(x)
                        case 5123: let x = raw.loadUnaligned(fromByteOffset: q, as: UInt16.self); v = norm ? Float(x) / 65535 : Float(x)
                        default: v = Float(raw.loadUnaligned(fromByteOffset: q, as: UInt32.self))
                        }
                        out[e * nc + c] = v
                    }
                }
            }
        }
        // sparse
        if let sp = a["sparse"] as? [String: Any], let n = sp["count"] as? Int,
           let ind = sp["indices"] as? [String: Any], let val = sp["values"] as? [String: Any] {
            let iv = try bufferView(ind["bufferView"] as? Int ?? 0), io = ind["byteOffset"] as? Int ?? 0
            let ict = ind["componentType"] as? Int ?? 5125
            let vv = try bufferView(val["bufferView"] as? Int ?? 0), vo = val["byteOffset"] as? Int ?? 0
            iv.withUnsafeBytes { ir in
                vv.withUnsafeBytes { vr in
                    for k in 0..<n {
                        let idx: Int
                        switch ict {
                        case 5121: idx = Int(ir.load(fromByteOffset: io + k, as: UInt8.self))
                        case 5123: idx = Int(ir.loadUnaligned(fromByteOffset: io + k * 2, as: UInt16.self))
                        default: idx = Int(ir.loadUnaligned(fromByteOffset: io + k * 4, as: UInt32.self))
                        }
                        guard idx < count else { continue }
                        for c in 0..<nc where ct == 5126 {
                            out[idx * nc + c] = vr.loadUnaligned(fromByteOffset: vo + (k * nc + c) * 4, as: Float.self)
                        }
                    }
                }
            }
        }
        return (out, nc)
    }

    func indices(_ index: Int) throws -> [UInt32] {
        let (f, _) = try floats(index)
        return f.map { UInt32($0) }
    }

    // MARK: ảnh & vật liệu

    private func image(_ i: Int) -> NSImage? {
        if let im = imageCache[i] { return im }
        let imgs = arr("images")
        guard i < imgs.count else { return nil }
        let d = imgs[i]
        var bytes: [UInt8]?
        if let bv = d["bufferView"] as? Int { bytes = try? bufferView(bv) }
        else if let uri = d["uri"] as? String { bytes = try? loadURI(uri) }
        guard let bytes, let im = NSImage(data: Data(bytes)) else { return nil }
        imageCache[i] = im
        stats.textures += 1
        return im
    }

    private func texture(_ info: [String: Any]?) -> (NSImage, [String: Any])? {
        guard let info, let ti = info["index"] as? Int else { return nil }
        let texs = arr("textures")
        guard ti < texs.count else { return nil }
        let t = texs[ti]
        let ext = t["extensions"] as? [String: Any]
        let src = (ext?["EXT_texture_webp"] as? [String: Any])?["source"] as? Int
            ?? t["source"] as? Int
        guard let src, let im = image(src) else { return nil }
        return (im, info)
    }

    private func apply(_ tex: (NSImage, [String: Any]), to p: SCNMaterialProperty) {
        p.contents = tex.0
        p.wrapS = .repeat
        p.wrapT = .repeat
        p.mipFilter = .linear
        p.mappingChannel = tex.1["texCoord"] as? Int ?? 0
        if let tt = (tex.1["extensions"] as? [String: Any])?["KHR_texture_transform"] as? [String: Any] {
            let off = tt["offset"] as? [Double] ?? [0, 0]
            let sc = tt["scale"] as? [Double] ?? [1, 1]
            let rot = tt["rotation"] as? Double ?? 0
            // uv' = T * R * S * uv
            var m = SCNMatrix4MakeScale(CGFloat(sc[0]), CGFloat(sc[1]), 1)
            if rot != 0 { m = SCNMatrix4Mult(m, SCNMatrix4MakeRotation(CGFloat(-rot), 0, 0, 1)) }
            m = SCNMatrix4Mult(m, SCNMatrix4MakeTranslation(CGFloat(off[0]), CGFloat(off[1]), 0))
            p.contentsTransform = m
            if let tc = tt["texCoord"] as? Int { p.mappingChannel = tc }
        }
    }

    private func material(_ i: Int?) -> SCNMaterial {
        if let i, let m = materialCache[i] { return m }
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(white: 0.8, alpha: 1)
        m.metalness.contents = 0.0
        m.roughness.contents = 0.6
        m.isDoubleSided = true
        guard let i, i < arr("materials").count else { return m }
        let d = arr("materials")[i]
        m.name = d["name"] as? String
        let pbr = d["pbrMetallicRoughness"] as? [String: Any] ?? [:]
        let f = pbr["baseColorFactor"] as? [Double] ?? [1, 1, 1, 1]
        let factor = NSColor(srgbRed: f[0], green: f[1], blue: f[2], alpha: f[3])
        if let t = texture(pbr["baseColorTexture"] as? [String: Any]) {
            apply(t, to: m.diffuse)
            if f[0] < 0.999 || f[1] < 0.999 || f[2] < 0.999 { m.multiply.contents = factor }
        } else {
            m.diffuse.contents = factor
        }
        m.metalness.contents = pbr["metallicFactor"] as? Double ?? 1.0
        m.roughness.contents = pbr["roughnessFactor"] as? Double ?? 1.0
        if let t = texture(pbr["metallicRoughnessTexture"] as? [String: Any]) {
            apply(t, to: m.metalness); m.metalness.textureComponents = .blue
            apply(t, to: m.roughness); m.roughness.textureComponents = .green
        }
        if let t = texture(d["normalTexture"] as? [String: Any]) { apply(t, to: m.normal) }
        if let t = texture(d["occlusionTexture"] as? [String: Any]) {
            apply(t, to: m.ambientOcclusion); m.ambientOcclusion.textureComponents = .red
        }
        if let t = texture(d["emissiveTexture"] as? [String: Any]) { apply(t, to: m.emission) }
        else if let e = d["emissiveFactor"] as? [Double], e.contains(where: { $0 > 0 }) {
            m.emission.contents = NSColor(srgbRed: e[0], green: e[1], blue: e[2], alpha: 1)
        }
        m.isDoubleSided = true   // xem trước: hiện cả mặt ngược / mặt mỏng một phía
        switch d["alphaMode"] as? String {
        case "BLEND":
            m.blendMode = .alpha
            m.transparencyMode = .dualLayer
            if f[3] < 1 { m.transparency = CGFloat(f[3]) }
        case "MASK":
            m.transparencyMode = .aOne
        default:
            m.transparencyMode = .singleLayer
            m.transparent.contents = NSColor.white   // bỏ qua kênh alpha của texture
        }
        if (d["extensions"] as? [String: Any])?["KHR_materials_unlit"] != nil { m.lightingModel = .constant }
        materialCache[i] = m
        return m
    }

    // MARK: mesh

    func primitive(_ p: [String: Any]) throws -> SCNGeometry? {
        let attrs = p["attributes"] as? [String: Int] ?? [:]
        guard let pi = attrs["POSITION"] else { return nil }
        let (pos, pc) = try floats(pi)
        guard pc == 3 else { return nil }
        let vcount = pos.count / 3
        var sources = [SCNGeometrySource]()
        sources.append(Self.source(pos, 3, .vertex))
        if let ni = attrs["NORMAL"] {
            var (n, nc) = try floats(ni)
            if nc == 3 {
                for i in stride(from: 0, to: n.count - 2, by: 3) {
                    let l = (n[i] * n[i] + n[i + 1] * n[i + 1] + n[i + 2] * n[i + 2]).squareRoot()
                    if l > 0 { n[i] /= l; n[i + 1] /= l; n[i + 2] /= l }
                }
                sources.append(Self.source(n, 3, .normal))
            }
        }
        for ch in 0..<4 {
            guard let ti = attrs["TEXCOORD_\(ch)"] else { break }
            let (t, tc) = try floats(ti)
            if tc == 2 { sources.append(Self.source(t, 2, .texcoord)) }
        }
        if let ci = attrs["COLOR_0"] {
            var (c, cc) = try floats(ci)
            if cc == 3 {
                var c4 = [Float](); c4.reserveCapacity(c.count / 3 * 4)
                for i in stride(from: 0, to: c.count - 2, by: 3) { c4 += [c[i], c[i + 1], c[i + 2], 1] }
                c = c4; cc = 4
            }
            if cc == 4 { sources.append(Self.source(c, 4, .color)) }
        }

        let mode = p["mode"] as? Int ?? 4
        var idx: [UInt32]
        if let ii = p["indices"] as? Int { idx = try indices(ii) } else { idx = (0..<UInt32(vcount)).map { $0 } }
        if idx.contains(where: { Int($0) >= vcount }) { idx = idx.map { min($0, UInt32(max(vcount - 1, 0))) } }

        // Không có pháp tuyến: tách đỉnh theo từng tam giác và tính pháp tuyến phẳng
        if attrs["NORMAL"] == nil, mode == 4, idx.count >= 3, idx.count <= 30_000_000 {
            let n = idx.count / 3 * 3
            var fp = [Float](repeating: 0, count: n * 3), fnrm = [Float](repeating: 0, count: n * 3)
            for t in stride(from: 0, to: n, by: 3) {
                let a = Int(idx[t]) * 3, b = Int(idx[t + 1]) * 3, c = Int(idx[t + 2]) * 3
                let p0 = SIMD3(pos[a], pos[a + 1], pos[a + 2]), p1 = SIMD3(pos[b], pos[b + 1], pos[b + 2]), p2 = SIMD3(pos[c], pos[c + 1], pos[c + 2])
                var nv = simd_cross(p1 - p0, p2 - p0)
                let l = simd_length(nv); if l > 0 { nv /= l }
                for (k, pp) in [p0, p1, p2].enumerated() {
                    let o = (t + k) * 3
                    fp[o] = pp.x; fp[o + 1] = pp.y; fp[o + 2] = pp.z
                    fnrm[o] = nv.x; fnrm[o + 1] = nv.y; fnrm[o + 2] = nv.z
                }
            }
            stats.vertices += vcount
            stats.triangles += n / 3
            let g = SCNGeometry(sources: [Self.source(fp, 3, .vertex), Self.source(fnrm, 3, .normal)],
                                elements: [SCNGeometryElement(indices: (0..<UInt32(n)).map { $0 }, primitiveType: .triangles)])
            g.firstMaterial = material(p["material"] as? Int)
            return g
        }
        let element: SCNGeometryElement
        switch mode {
        case 4:
            let n = idx.count / 3 * 3
            if n < idx.count { idx.removeLast(idx.count - n) }
            element = SCNGeometryElement(indices: idx, primitiveType: .triangles)
            stats.triangles += n / 3
        case 5: // strip
            var t = [UInt32]()
            if idx.count >= 3 { for i in 0..<(idx.count - 2) { t += i % 2 == 0 ? [idx[i], idx[i + 1], idx[i + 2]] : [idx[i + 1], idx[i], idx[i + 2]] } }
            element = SCNGeometryElement(indices: t, primitiveType: .triangles)
            stats.triangles += t.count / 3
        case 6: // fan
            var t = [UInt32]()
            if idx.count >= 3 { for i in 1..<(idx.count - 1) { t += [idx[0], idx[i], idx[i + 1]] } }
            element = SCNGeometryElement(indices: t, primitiveType: .triangles)
            stats.triangles += t.count / 3
        case 1:
            element = SCNGeometryElement(indices: idx, primitiveType: .line)
        case 0:
            element = SCNGeometryElement(indices: idx, primitiveType: .point)
            stats.points += idx.count
            element.pointSize = 2
            element.minimumPointScreenSpaceRadius = 1
            element.maximumPointScreenSpaceRadius = 3
        default:
            return nil
        }
        stats.vertices += vcount
        let g = SCNGeometry(sources: sources, elements: [element])
        g.firstMaterial = material(p["material"] as? Int)
        if attrs["COLOR_0"] != nil, p["material"] == nil { g.firstMaterial?.diffuse.contents = NSColor.white }
        if attrs["NORMAL"] == nil { g.firstMaterial?.lightingModel = .constant }
        return g
    }

    private static func source(_ f: [Float], _ n: Int, _ sem: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        let data = f.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometrySource(data: data, semantic: sem, vectorCount: f.count / n, usesFloatComponents: true,
                                 componentsPerVector: n, bytesPerComponent: 4, dataOffset: 0, dataStride: 4 * n)
    }

    // MARK: cảnh

    func makeScene() throws -> SCNScene {
        let scene = SCNScene()
        let nodes = arr("nodes")
        let scenes = arr("scenes")
        var roots: [Int]
        if let si = json["scene"] as? Int ?? (scenes.isEmpty ? nil : 0), si < scenes.count {
            roots = scenes[si]["nodes"] as? [Int] ?? []
        } else {
            // không có scene: lấy các node không phải con của ai
            let children = Set(nodes.flatMap { $0["children"] as? [Int] ?? [] })
            roots = nodes.indices.filter { !children.contains($0) }
        }
        let container = SCNNode()
        container.name = "gltf"
        var visited = Set<Int>()
        func build(_ i: Int, depth: Int) throws -> SCNNode? {
            guard i < nodes.count, depth < 64, !visited.contains(i) else { return nil }
            visited.insert(i)
            let d = nodes[i]
            let node = SCNNode()
            node.name = d["name"] as? String
            if let m = d["matrix"] as? [Double], m.count == 16 {
                node.simdTransform = simd_float4x4(columns: (
                    SIMD4(Float(m[0]), Float(m[1]), Float(m[2]), Float(m[3])),
                    SIMD4(Float(m[4]), Float(m[5]), Float(m[6]), Float(m[7])),
                    SIMD4(Float(m[8]), Float(m[9]), Float(m[10]), Float(m[11])),
                    SIMD4(Float(m[12]), Float(m[13]), Float(m[14]), Float(m[15]))))
            } else {
                if let t = d["translation"] as? [Double], t.count == 3 { node.simdPosition = SIMD3(Float(t[0]), Float(t[1]), Float(t[2])) }
                if let r = d["rotation"] as? [Double], r.count == 4 {
                    node.simdOrientation = simd_quatf(ix: Float(r[0]), iy: Float(r[1]), iz: Float(r[2]), r: Float(r[3]))
                }
                if let s = d["scale"] as? [Double], s.count == 3 { node.simdScale = SIMD3(Float(s[0]), Float(s[1]), Float(s[2])) }
            }
            if let mi = d["mesh"] as? Int, mi < arr("meshes").count {
                stats.meshes += 1
                let prims = arr("meshes")[mi]["primitives"] as? [[String: Any]] ?? []
                for p in prims {
                    if let g = try primitive(p) {
                        if prims.count == 1 { node.geometry = g } else { node.addChildNode(SCNNode(geometry: g)) }
                    }
                }
            }
            for c in d["children"] as? [Int] ?? [] {
                if let cn = try build(c, depth: depth + 1) { node.addChildNode(cn) }
            }
            return node
        }
        for r in roots { if let n = try build(r, depth: 0) { container.addChildNode(n) } }
        if container.childNodes.isEmpty, !arr("meshes").isEmpty {
            // file chỉ có mesh, không có node
            for m in arr("meshes") {
                for p in m["primitives"] as? [[String: Any]] ?? [] {
                    if let g = try primitive(p) { container.addChildNode(SCNNode(geometry: g)) }
                }
            }
        }
        guard stats.triangles + stats.points + stats.vertices > 0 else { throw GLTFError(msg: "File không có hình 3D nào để hiển thị") }
        scene.rootNode.addChildNode(container)
        return scene
    }
}

private extension Data {
    func le32(_ o: Int) -> UInt32 {
        withUnsafeBytes { $0.loadUnaligned(fromByteOffset: o, as: UInt32.self) }
    }
}
