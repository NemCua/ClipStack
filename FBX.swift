// Đọc file .fbx (nhị phân 7.x và dạng chữ) thành cảnh SceneKit để xem trước.
// Hỗ trợ: mesh, cây node + biến đổi, màu vật liệu, texture (nhúng sẵn hoặc file cạnh bên), trục Z-up.
// Chưa hỗ trợ: hoạt ảnh, skin (hiện ở tư thế gốc).

import Foundation
import SceneKit
import AppKit
import Compression
import simd

// MARK: - Cây node FBX

enum FBXValue {
    case int(Int64), double(Double), string(String), raw(Data)
    case doubles([Double]), ints([Int64])

    var number: Double? {
        switch self { case .int(let i): return Double(i); case .double(let d): return d; default: return nil }
    }
    var string: String? { if case .string(let s) = self { return s }; return nil }
    var key: String {
        switch self {
        case .int(let i): return String(i)
        case .double(let d): return String(Int64(d))
        case .string(let s): return s
        default: return ""
        }
    }
    var doubleArray: [Double] {
        switch self {
        case .doubles(let a): return a
        case .ints(let a): return a.map(Double.init)
        default: return number.map { [$0] } ?? []
        }
    }
    var intArray: [Int64] {
        switch self {
        case .ints(let a): return a
        case .doubles(let a): return a.map { Int64($0) }
        default: return number.map { [Int64($0)] } ?? []
        }
    }
}

final class FBXNode {
    let name: String
    var props: [FBXValue]
    var children: [FBXNode] = []
    init(_ name: String, _ props: [FBXValue] = []) { self.name = name; self.props = props }
    func child(_ n: String) -> FBXNode? { children.first { $0.name == n } }
    func all(_ n: String) -> [FBXNode] { children.filter { $0.name == n } }
    /// Giá trị dạng mảng của node con (vd Vertices, PolygonVertexIndex)
    func array(_ n: String) -> FBXValue? {
        guard let c = child(n) else { return nil }
        if let p = c.props.first, c.props.count == 1 {
            switch p { case .doubles, .ints: return p; default: break }
        }
        // dạng chữ: "Vertices: *N { a: 1,2,3 }" hoặc "Vertices: 1,2,3"
        let src = c.child("a")?.props ?? c.props
        let nums = src.compactMap(\.number)
        if src.allSatisfy({ if case .int = $0 { return true }; return false }) { return .ints(nums.map { Int64($0) }) }
        return .doubles(nums)
    }
    func str(_ n: String) -> String? { child(n)?.props.first?.string }
}

struct FBXError: LocalizedError {
    let msg: String
    var errorDescription: String? { msg }
}

// MARK: - Đọc nhị phân

enum FBXBinary {
    static func parse(_ d: Data) throws -> (FBXNode, Int) {
        let version = Int(d.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 23, as: UInt32.self) })
        let wide = version >= 7500
        let root = FBXNode("")
        try d.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var off = 27
            func u32(_ o: Int) throws -> Int {
                guard o + 4 <= raw.count else { throw FBXError(msg: "File FBX bị cắt cụt") }
                return Int(raw.loadUnaligned(fromByteOffset: o, as: UInt32.self))
            }
            func u64(_ o: Int) throws -> Int {
                guard o + 8 <= raw.count else { throw FBXError(msg: "File FBX bị cắt cụt") }
                return Int(clamping: raw.loadUnaligned(fromByteOffset: o, as: UInt64.self))
            }
            func readNode(_ depth: Int) throws -> FBXNode? {
                guard depth < 64 else { throw FBXError(msg: "FBX lồng quá sâu") }
                let end = wide ? try u64(off) : try u32(off)
                let numProps = wide ? try u64(off + 8) : try u32(off + 4)
                off += wide ? 24 : 12
                guard off < raw.count else { throw FBXError(msg: "File FBX bị cắt cụt") }
                let nameLen = Int(raw[off]); off += 1
                if end == 0 { off += nameLen; return nil }   // bản ghi rỗng
                guard end <= raw.count, off + nameLen <= raw.count else { throw FBXError(msg: "File FBX hỏng") }
                let name = String(decoding: UnsafeRawBufferPointer(rebasing: raw[off..<off + nameLen]), as: UTF8.self)
                off += nameLen
                let node = FBXNode(name)
                node.props.reserveCapacity(numProps)
                for _ in 0..<numProps { node.props.append(try readProp()) }
                while off < end {
                    let before = off
                    if let c = try readNode(depth + 1) { node.children.append(c) }
                    else if off >= end { break }
                    if off == before { break }
                }
                off = end
                return node
            }
            func readProp() throws -> FBXValue {
                guard off < raw.count else { throw FBXError(msg: "File FBX bị cắt cụt") }
                let t = raw[off]; off += 1
                func need(_ n: Int) throws { if off + n > raw.count { throw FBXError(msg: "File FBX bị cắt cụt") } }
                switch t {
                case UInt8(ascii: "Y"): try need(2); defer { off += 2 }; return .int(Int64(raw.loadUnaligned(fromByteOffset: off, as: Int16.self)))
                case UInt8(ascii: "C"): try need(1); defer { off += 1 }; return .int(Int64(raw[off]))
                case UInt8(ascii: "I"): try need(4); defer { off += 4 }; return .int(Int64(raw.loadUnaligned(fromByteOffset: off, as: Int32.self)))
                case UInt8(ascii: "F"): try need(4); defer { off += 4 }; return .double(Double(raw.loadUnaligned(fromByteOffset: off, as: Float.self)))
                case UInt8(ascii: "D"): try need(8); defer { off += 8 }; return .double(raw.loadUnaligned(fromByteOffset: off, as: Double.self))
                case UInt8(ascii: "L"): try need(8); defer { off += 8 }; return .int(raw.loadUnaligned(fromByteOffset: off, as: Int64.self))
                case UInt8(ascii: "S"), UInt8(ascii: "R"):
                    let n = try u32(off); off += 4
                    try need(n)
                    let bytes = Data(UnsafeRawBufferPointer(rebasing: raw[off..<off + n]))
                    off += n
                    if t == UInt8(ascii: "R") { return .raw(bytes) }
                    // tên dạng "Name\0\u{1}Class" → "Class::Name" như bản chữ
                    var s = String(decoding: bytes, as: UTF8.self)
                    if let r = s.range(of: "\u{0}\u{1}") { s = String(s[r.upperBound...]) + "::" + String(s[..<r.lowerBound]) }
                    return .string(s)
                case UInt8(ascii: "f"), UInt8(ascii: "d"), UInt8(ascii: "l"), UInt8(ascii: "i"), UInt8(ascii: "b"):
                    let count = try u32(off), enc = try u32(off + 4), clen = try u32(off + 8)
                    off += 12
                    try need(clen)
                    let es = (t == UInt8(ascii: "d") || t == UInt8(ascii: "l")) ? 8 : (t == UInt8(ascii: "b") ? 1 : 4)
                    var buf: Data
                    if enc == 1 {
                        buf = try inflate(UnsafeRawBufferPointer(rebasing: raw[off..<off + clen]), size: count * es)
                    } else {
                        buf = Data(UnsafeRawBufferPointer(rebasing: raw[off..<off + min(clen, count * es)]))
                    }
                    off += clen
                    if buf.count < count * es { buf.append(Data(count: count * es - buf.count)) }
                    return buf.withUnsafeBytes { b in
                        switch t {
                        case UInt8(ascii: "d"): return .doubles((0..<count).map { b.loadUnaligned(fromByteOffset: $0 * 8, as: Double.self) })
                        case UInt8(ascii: "f"): return .doubles((0..<count).map { Double(b.loadUnaligned(fromByteOffset: $0 * 4, as: Float.self)) })
                        case UInt8(ascii: "l"): return .ints((0..<count).map { b.loadUnaligned(fromByteOffset: $0 * 8, as: Int64.self) })
                        case UInt8(ascii: "i"): return .ints((0..<count).map { Int64(b.loadUnaligned(fromByteOffset: $0 * 4, as: Int32.self)) })
                        default: return .ints((0..<count).map { Int64(b[$0]) })
                        }
                    }
                default:
                    throw FBXError(msg: "FBX có kiểu dữ liệu lạ '\(Character(UnicodeScalar(t)))'")
                }
            }
            while off + 13 < raw.count {
                let before = off
                guard let n = try readNode(0) else { break }
                root.children.append(n)
                if off <= before { break }
            }
        }
        return (root, version)
    }

    /// Giải nén zlib (bỏ 2 byte đầu, phần còn lại là deflate thô)
    static func inflate(_ src: UnsafeRawBufferPointer, size: Int) throws -> Data {
        guard src.count > 2, size > 0 else { return Data(count: size) }
        var out = Data(count: size)
        let n = out.withUnsafeMutableBytes { dst in
            compression_decode_buffer(dst.bindMemory(to: UInt8.self).baseAddress!, size,
                                      src.bindMemory(to: UInt8.self).baseAddress! + 2, src.count - 2,
                                      nil, COMPRESSION_ZLIB)
        }
        guard n > 0 else { throw FBXError(msg: "Không giải nén được dữ liệu FBX") }
        return out
    }
}

// MARK: - Đọc dạng chữ

enum FBXASCII {
    static func parse(_ d: Data) throws -> (FBXNode, Int) {
        let bytes = [UInt8](d)
        var i = 0
        let n = bytes.count
        let root = FBXNode("")
        var stack: [FBXNode] = [root]
        var version = 6100

        func skipSpace() {
            while i < n {
                let c = bytes[i]
                if c == 0x3B { while i < n && bytes[i] != 0x0A { i += 1 } }        // ; chú thích
                else if c == 0x20 || c == 0x09 || c == 0x0D || c == 0x0A || c == 0x2C { i += 1 }
                else { break }
            }
        }
        func isIdent(_ c: UInt8) -> Bool {
            (c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A) || (c >= 0x30 && c <= 0x39) || c == 0x5F || c == 0x7C || c == 0x2D || c == 0x2E || c == 0x2B
        }

        while true {
            skipSpace()
            guard i < n else { break }
            if bytes[i] == 0x7D { // }
                i += 1
                if stack.count > 1 { stack.removeLast() }
                continue
            }
            // tên node "Name:"
            let s = i
            while i < n && isIdent(bytes[i]) { i += 1 }
            guard i < n, bytes[i] == 0x3A, i > s else {
                // ký tự lạ: bỏ qua dòng
                while i < n && bytes[i] != 0x0A { i += 1 }
                continue
            }
            let name = String(decoding: bytes[s..<i], as: UTF8.self)
            i += 1
            let node = FBXNode(name)
            // thuộc tính tới cuối dòng hoặc '{'
            var opens = false
            lineLoop: while i < n {
                let c = bytes[i]
                switch c {
                case 0x20, 0x09, 0x2C, 0x0D: i += 1
                case 0x0A:
                    // số liệu xuống dòng (mảng kiểu cũ): dòng sau bắt đầu bằng số hoặc dấu phẩy thì đọc tiếp
                    var j = i + 1
                    while j < n && (bytes[j] == 0x20 || bytes[j] == 0x09 || bytes[j] == 0x0D) { j += 1 }
                    if node.props.count > 0, j < n, (bytes[j] == 0x2C || (bytes[j] >= 0x30 && bytes[j] <= 0x39) || bytes[j] == 0x2D),
                       !(j + 1 < n && isIdent(bytes[j]) && lineHasColon(bytes, j)) {
                        i = j
                    } else { i += 1; break lineLoop }
                case 0x7B: i += 1; opens = true; break lineLoop
                case 0x3B: while i < n && bytes[i] != 0x0A { i += 1 }
                case 0x22:
                    let a = i + 1
                    var b = a
                    while b < n && bytes[b] != 0x22 { b += 1 }
                    node.props.append(.string(String(decoding: bytes[a..<b], as: UTF8.self)))
                    i = b + 1
                case 0x2A: // *N (số phần tử mảng)
                    i += 1
                    while i < n && isIdent(bytes[i]) { i += 1 }
                default:
                    let a = i
                    while i < n && isIdent(bytes[i]) { i += 1 }
                    if i == a { i += 1; continue }
                    let tok = String(decoding: bytes[a..<i], as: UTF8.self)
                    if let v = Int64(tok) { node.props.append(.int(v)) }
                    else if let v = Double(tok) { node.props.append(.double(v)) }
                    else { node.props.append(.string(tok)) }
                }
            }
            stack.last!.children.append(node)
            if name == "FBXVersion", let v = node.props.first?.number { version = Int(v) }
            if opens { stack.append(node) }
        }
        if let hv = root.child("FBXHeaderExtension")?.child("FBXVersion")?.props.first?.number { version = Int(hv) }
        return (root, version)
    }

    private static func lineHasColon(_ b: [UInt8], _ j: Int) -> Bool {
        var k = j
        while k < b.count && b[k] != 0x0A { if b[k] == 0x3A { return true }; if b[k] == 0x2C { return false }; k += 1 }
        return false
    }
}

// MARK: - Dựng cảnh

final class FBXLoader {
    struct Stats { var triangles = 0; var vertices = 0; var meshes = 0; var textures = 0; var version = 0 }
    var stats = Stats()
    private let root: FBXNode
    private let dir: URL
    private var objects: [String: FBXNode] = [:]
    private var children: [String: [(String, String?)]] = [:]   // cha → [(con, thuộc tính)]
    private var parentOf: [String: String] = [:]
    private var imageCache: [String: NSImage] = [:]

    init(url: URL) throws {
        let d = try Data(contentsOf: url, options: .mappedIfSafe)
        dir = url.deletingLastPathComponent()
        if d.count > 27, d.prefix(18) == Data("Kaydara FBX Binary".utf8) {
            (root, stats.version) = try FBXBinary.parse(d)
        } else {
            (root, stats.version) = try FBXASCII.parse(d)
        }
        guard let objs = root.child("Objects") else { throw FBXError(msg: "File FBX không có phần Objects") }
        for o in objs.children {
            guard let k = o.props.first?.key, !k.isEmpty else { continue }
            objects[k] = o
        }
        for c in (root.child("Connections")?.children ?? []) where c.name == "C" || c.name == "Connect" {
            guard c.props.count >= 3 else { continue }
            let child = c.props[1].key, parent = c.props[2].key
            let prop = c.props.count > 3 ? c.props[3].string : nil
            children[parent, default: []].append((child, prop))
            if objects[child]?.name == "Model" { parentOf[child] = parent }
        }
    }

    // Thuộc tính trong Properties70 / Properties60
    private func props(_ n: FBXNode) -> [String: [FBXValue]] {
        var out: [String: [FBXValue]] = [:]
        for p in (n.child("Properties70")?.all("P") ?? []) + (n.child("Properties60")?.all("Property") ?? []) {
            guard let k = p.props.first?.string else { continue }
            out[k] = Array(p.props.dropFirst())
        }
        return out
    }
    private func vec3(_ p: [String: [FBXValue]], _ k: String, _ def: SIMD3<Double>) -> SIMD3<Double> {
        guard let v = p[k] else { return def }
        let nums = v.compactMap(\.number)
        guard nums.count >= 3 else { return def }
        return SIMD3(nums[nums.count - 3], nums[nums.count - 2], nums[nums.count - 1])
    }

    private func eulerXYZ(_ deg: SIMD3<Double>) -> simd_quatd {
        let r = deg * .pi / 180
        let qx = simd_quatd(angle: r.x, axis: [1, 0, 0])
        let qy = simd_quatd(angle: r.y, axis: [0, 1, 0])
        let qz = simd_quatd(angle: r.z, axis: [0, 0, 1])
        return qz * qy * qx
    }

    private func matrix(t: SIMD3<Double>, r: simd_quatd, s: SIMD3<Double>) -> simd_double4x4 {
        var m = simd_double4x4(r)
        m.columns.0 *= s.x; m.columns.1 *= s.y; m.columns.2 *= s.z
        m.columns.3 = SIMD4(t.x, t.y, t.z, 1)
        return m
    }

    private func f4(_ m: simd_double4x4) -> simd_float4x4 {
        simd_float4x4(columns: (SIMD4<Float>(m.columns.0), SIMD4<Float>(m.columns.1), SIMD4<Float>(m.columns.2), SIMD4<Float>(m.columns.3)))
    }

    private func localTransform(_ model: FBXNode) -> simd_double4x4 {
        let p = props(model)
        let t = vec3(p, "Lcl Translation", .zero)
        let r = vec3(p, "Lcl Rotation", .zero)
        let s = vec3(p, "Lcl Scaling", .one)
        let pre = vec3(p, "PreRotation", .zero)
        let post = vec3(p, "PostRotation", .zero)
        let q = eulerXYZ(pre) * eulerXYZ(r) * eulerXYZ(post).inverse
        return matrix(t: t, r: q, s: s)
    }

    private func geometricTransform(_ model: FBXNode) -> simd_double4x4 {
        let p = props(model)
        return matrix(t: vec3(p, "GeometricTranslation", .zero),
                      r: eulerXYZ(vec3(p, "GeometricRotation", .zero)),
                      s: vec3(p, "GeometricScaling", .one))
    }

    // MARK: vật liệu

    private func image(for tex: FBXNode) -> NSImage? {
        let id = tex.props.first?.key ?? ""
        if let im = imageCache[id] { return im }
        var img: NSImage?
        // ảnh nhúng sẵn trong Video nối vào texture
        for (cid, _) in children[id] ?? [] {
            if let v = objects[cid], v.name == "Video", case .raw(let d)? = v.child("Content")?.props.first, d.count > 4 {
                img = NSImage(data: d)
                if img != nil { break }
            }
        }
        if img == nil {
            var names: [String] = []
            for k in ["RelativeFilename", "FileName", "Filename"] { if let s = tex.str(k), !s.isEmpty { names.append(s) } }
            for (cid, _) in children[id] ?? [] {
                if let v = objects[cid], v.name == "Video" {
                    for k in ["RelativeFilename", "FileName", "Filename"] { if let s = v.str(k), !s.isEmpty { names.append(s) } }
                }
            }
            var tried = Set<String>()
            outer: for raw in names {
                let n = raw.replacingOccurrences(of: "\\", with: "/")
                let base = (n as NSString).lastPathComponent
                let cands = [n.hasPrefix("/") ? n : dir.appendingPathComponent(n).path,
                             dir.appendingPathComponent(base).path,
                             dir.appendingPathComponent("textures/" + base).path,
                             dir.appendingPathComponent("Textures/" + base).path,
                             dir.deletingLastPathComponent().appendingPathComponent("textures/" + base).path,
                             dir.deletingLastPathComponent().appendingPathComponent("Textures/" + base).path]
                for c in cands where !tried.contains(c) {
                    tried.insert(c)
                    if let im = NSImage(contentsOfFile: c) { img = im; break outer }
                }
            }
        }
        if let img { imageCache[id] = img; stats.textures += 1 }
        return img
    }

    private func material(_ id: String) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.metalness.contents = 0.0
        m.roughness.contents = 0.7
        m.isDoubleSided = true
        m.diffuse.contents = NSColor(white: 0.8, alpha: 1)
        guard let node = objects[id] else { return m }
        let p = props(node)
        if let c = p["DiffuseColor"] ?? p["Diffuse"] {
            let n = c.compactMap(\.number)
            if n.count >= 3 { m.diffuse.contents = NSColor(srgbRed: n[n.count - 3], green: n[n.count - 2], blue: n[n.count - 1], alpha: 1) }
        }
        for (cid, prop) in children[id] ?? [] {
            guard let t = objects[cid], t.name == "Texture" else { continue }
            let pr = (prop ?? "").lowercased()
            guard let im = image(for: t) else { continue }
            let target: SCNMaterialProperty?
            if pr.contains("normal") || pr.contains("bump") { target = m.normal }
            else if pr.contains("diffuse") || pr.contains("base") || pr.contains("albedo") || pr.isEmpty { target = m.diffuse }
            else if pr.contains("emissive") { target = m.emission }
            else { target = nil }
            if let target {
                target.contents = im
                target.wrapS = .repeat; target.wrapT = .repeat
                target.mipFilter = .linear
            }
        }
        return m
    }

    // MARK: lưới

    private func layerValues(_ layer: FBXNode?, data key: String, index ikey: String, comps: Int,
                             polyVertex: Int, vertex: Int, polygon: Int) -> [Double]? {
        guard let layer, let arr = layer.array(key)?.doubleArray, !arr.isEmpty else { return nil }
        let mapping = layer.str("MappingInformationType") ?? "ByPolygonVertex"
        let ref = layer.str("ReferenceInformationType") ?? "Direct"
        let idx = (ref == "IndexToDirect" || ref == "Index") ? layer.array(ikey)?.intArray : nil
        var k: Int
        switch mapping {
        case "ByVertice", "ByVertex", "ByControlPoint": k = vertex
        case "ByPolygon": k = polygon
        case "AllSame": k = 0
        default: k = polyVertex
        }
        if let idx { k = k < idx.count ? Int(idx[k]) : 0 }
        let o = k * comps
        guard k >= 0, o + comps <= arr.count else { return nil }
        return Array(arr[o..<o + comps])
    }

    private func geometry(_ g: FBXNode, materials: [SCNMaterial]) -> SCNGeometry? {
        guard let verts = g.array("Vertices")?.doubleArray, verts.count >= 9,
              let pvi = g.array("PolygonVertexIndex")?.intArray, pvi.count >= 3 else { return nil }
        let normalsLayer = g.child("LayerElementNormal")
        let uvLayer = g.child("LayerElementUV")
        let matLayer = g.child("LayerElementMaterial")
        let matIdx = matLayer?.array("Materials")?.intArray ?? []
        let matAllSame = (matLayer?.str("MappingInformationType") ?? "") == "AllSame"
        let vcount = verts.count / 3

        var pos = [Float](), nrm = [Float](), uv = [Float]()
        pos.reserveCapacity(pvi.count * 3)
        let hasN = normalsLayer != nil, hasUV = uvLayer != nil
        var groups: [Int: [UInt32]] = [:]
        var polyStart = 0, polygon = 0
        var flatNeeded = !hasN

        for (k, raw) in pvi.enumerated() {
            let end = raw < 0
            let vi = Int(end ? ~raw : raw)
            let v = (vi >= 0 && vi < vcount) ? vi : 0
            pos += [Float(verts[v * 3]), Float(verts[v * 3 + 1]), Float(verts[v * 3 + 2])]
            if hasN {
                if let n = layerValues(normalsLayer, data: "Normals", index: "NormalsIndex", comps: 3, polyVertex: k, vertex: v, polygon: polygon) {
                    nrm += n.map(Float.init)
                } else { nrm += [0, 1, 0]; flatNeeded = true }
            }
            if hasUV {
                if let t = layerValues(uvLayer, data: "UV", index: "UVIndex", comps: 2, polyVertex: k, vertex: v, polygon: polygon) {
                    uv += [Float(t[0]), Float(1 - t[1])]
                } else { uv += [0, 0] }
            }
            if end {
                let count = k - polyStart + 1
                if count >= 3 {
                    let mi = matAllSame ? Int(matIdx.first ?? 0) : (polygon < matIdx.count ? Int(matIdx[polygon]) : 0)
                    var tri = groups[mi] ?? []
                    for j in 1..<(count - 1) { tri += [UInt32(polyStart), UInt32(polyStart + j), UInt32(polyStart + j + 1)] }
                    groups[mi] = tri
                    stats.triangles += count - 2
                }
                polyStart = k + 1
                polygon += 1
            }
        }
        guard !groups.isEmpty else { return nil }
        stats.vertices += vcount

        if flatNeeded {
            // tính pháp tuyến phẳng theo từng đa giác (đỉnh đã tách riêng nên gán thẳng được)
            nrm = [Float](repeating: 0, count: pos.count)
            for (_, tri) in groups {
                for t in stride(from: 0, to: tri.count, by: 3) {
                    let a = Int(tri[t]) * 3, b = Int(tri[t + 1]) * 3, c = Int(tri[t + 2]) * 3
                    let p0 = SIMD3(pos[a], pos[a + 1], pos[a + 2]), p1 = SIMD3(pos[b], pos[b + 1], pos[b + 2]), p2 = SIMD3(pos[c], pos[c + 1], pos[c + 2])
                    let fn = simd_cross(p1 - p0, p2 - p0)
                    for o in [a, b, c] { nrm[o] += fn.x; nrm[o + 1] += fn.y; nrm[o + 2] += fn.z }
                }
            }
            for i in stride(from: 0, to: nrm.count, by: 3) {
                let v = simd_normalize(SIMD3(nrm[i], nrm[i + 1], nrm[i + 2]))
                if v.x.isFinite { nrm[i] = v.x; nrm[i + 1] = v.y; nrm[i + 2] = v.z }
            }
        }

        var sources = [src(pos, 3, .vertex), src(nrm, 3, .normal)]
        if hasUV { sources.append(src(uv, 2, .texcoord)) }
        let keys = groups.keys.sorted()
        let elements = keys.map { SCNGeometryElement(indices: groups[$0]!, primitiveType: .triangles) }
        let geo = SCNGeometry(sources: sources, elements: elements)
        geo.materials = keys.map { $0 >= 0 && $0 < materials.count ? materials[$0] : (materials.first ?? fallbackMaterial) }
        return geo
    }

    private lazy var fallbackMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor(white: 0.8, alpha: 1)
        m.roughness.contents = 0.7
        m.isDoubleSided = true
        return m
    }()

    private func src(_ f: [Float], _ n: Int, _ sem: SCNGeometrySource.Semantic) -> SCNGeometrySource {
        let data = f.withUnsafeBufferPointer { Data(buffer: $0) }
        return SCNGeometrySource(data: data, semantic: sem, vectorCount: f.count / n, usesFloatComponents: true,
                                 componentsPerVector: n, bytesPerComponent: 4, dataOffset: 0, dataStride: 4 * n)
    }

    // MARK: cảnh

    func makeScene() throws -> SCNScene {
        let scene = SCNScene()
        let top = SCNNode()
        top.name = "fbx"
        var built: [String: SCNNode] = [:]

        func build(_ id: String, depth: Int) -> SCNNode? {
            if let b = built[id] { return b }
            guard depth < 128, let model = objects[id], model.name == "Model" else { return nil }
            let node = SCNNode()
            node.name = model.props.count > 1 ? model.props[1].string : nil
            node.simdTransform = f4(localTransform(model))
            built[id] = node
            let kids = children[id] ?? []
            let mats = kids.compactMap { objects[$0.0]?.name == "Material" ? material($0.0) : nil }
            var geos = kids.compactMap { objects[$0.0]?.name == "Geometry" ? objects[$0.0] : nil }
            if geos.isEmpty, model.child("Vertices") != nil { geos = [model] }   // FBX 6: lưới nằm ngay trong Model
            for g in geos {
                if let geo = geometry(g, materials: mats.isEmpty ? [fallbackMaterial] : mats) {
                    stats.meshes += 1
                    let gn = SCNNode(geometry: geo)
                    gn.simdTransform = f4(geometricTransform(model))
                    node.addChildNode(gn)
                }
            }
            for (cid, _) in kids { if let c = build(cid, depth: depth + 1) { node.addChildNode(c) } }
            return node
        }

        let rootIDs = Set(["0", "Model::Scene", "Scene"])
        for (id, o) in objects where o.name == "Model" {
            let parent = parentOf[id]
            if parent == nil || rootIDs.contains(parent!) || objects[parent!]?.name != "Model" {
                if let n = build(id, depth: 0) { top.addChildNode(n) }
            }
        }
        guard stats.triangles > 0 else {
            throw FBXError(msg: objects.values.contains { $0.name == "AnimationStack" || $0.name == "Takes" }
                           ? "File này chỉ chứa hoạt ảnh / xương, không có hình 3D để hiển thị"
                           : "File FBX không có lưới 3D nào để hiển thị")
        }
        // Trục hướng lên: Z-up → xoay về Y-up
        let gs = root.child("GlobalSettings").map(props) ?? [:]
        let up = gs["UpAxis"]?.compactMap(\.number).last ?? 1
        let upSign = gs["UpAxisSign"]?.compactMap(\.number).last ?? 1
        if up == 2 { top.eulerAngles.x = CGFloat(upSign >= 0 ? -Double.pi / 2 : Double.pi / 2) }
        else if up == 1 && upSign < 0 { top.eulerAngles.x = .pi }
        scene.rootNode.addChildNode(top)
        return scene
    }
}
