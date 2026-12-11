// Giải nén EXT_meshopt_compression (port từ meshopt_decoder_reference.js, MIT, Arseny Kapoulkine / Jasper St. Pierre)

import Foundation

enum MeshoptError: Error { case bad(String) }

enum Meshopt {
    @inline(__always) static func dezig(_ v: UInt32) -> UInt32 { (v >> 1) ^ (0 &- (v & 1)) }

    static func decode(mode: String, filter: String?, count: Int, stride: Int, source: [UInt8]) throws -> [UInt8] {
        var out = [UInt8](repeating: 0, count: count * stride)
        switch mode {
        case "ATTRIBUTES": try vertex(&out, count, stride, source, filter)
        case "TRIANGLES": try triangles(&out, count, stride, source)
        case "INDICES": try sequence(&out, count, stride, source)
        default: throw MeshoptError.bad("mode \(mode)")
        }
        return out
    }

    // MARK: vertex codec
    static func vertex(_ target: inout [UInt8], _ elementCount: Int, _ byteStride: Int, _ src: [UInt8], _ filter: String?) throws {
        guard let h = src.first, h == 0xa0 || h == 0xa1 else { throw MeshoptError.bad("vertex header") }
        let version = Int(h & 0x0f)
        let maxBlock = min((0x2000 / byteStride) & ~0x0f, 0x100)
        var deltas = [UInt8](repeating: 0, count: maxBlock * byteStride)
        let tailSize = version == 0 ? byteStride : byteStride + byteStride / 4
        let tailOffs = src.count - tailSize
        guard tailOffs > 0 else { throw MeshoptError.bad("tail") }
        var temp = Array(src[tailOffs..<tailOffs + byteStride])
        let channels: [UInt8] = version == 0 ? [] : Array(src[(tailOffs + byteStride)..<(tailOffs + tailSize)])
        var s = 1
        let headerModes: [[Int]] = [[0, 2, 4, 8], [0, 1, 2, 4], [1, 2, 4, 8]]

        func rd(_ i: Int) throws -> UInt8 {
            guard i < src.count else { throw MeshoptError.bad("overrun") }
            return src[i]
        }

        var base = 0
        while base < elementCount {
            let n = min(elementCount - base, maxBlock)
            let groupCount = ((n + 0x0f) & ~0x0f) >> 4
            let headerBytes = ((groupCount + 3) & ~3) >> 2
            let controlOffs = s
            s += version == 0 ? 0 : byteStride / 4
            for i in deltas.indices { deltas[i] = 0 }

            for byte in 0..<byteStride {
                let deltaBase = byte * n
                let control = version == 0 ? 0 : Int((try rd(controlOffs + (byte >> 2)) >> UInt8((byte & 3) << 1)) & 3)
                if control == 2 { continue }
                if control == 3 {
                    guard s + n <= src.count else { throw MeshoptError.bad("overrun") }
                    for k in 0..<n { deltas[deltaBase + k] = src[s + k] }
                    s += n
                    continue
                }
                let headerOffs = s
                s += headerBytes
                for group in 0..<groupCount {
                    let mode = Int((try rd(headerOffs + (group >> 2)) >> UInt8((group & 3) << 1)) & 3)
                    let bits = headerModes[version == 0 ? 0 : control + 1][mode]
                    let d = deltaBase + (group << 4)
                    switch bits {
                    case 0: break
                    case 1:
                        let sb = s; s += 2
                        for m in 0..<16 {
                            var v = (try rd(sb + (m >> 3)) >> UInt8(m & 7)) & 1
                            if v == 1 { v = try rd(s); s += 1 }
                            if d + m < deltas.count { deltas[d + m] = v }
                        }
                    case 2:
                        let sb = s; s += 4
                        for m in 0..<16 {
                            var v = (try rd(sb + (m >> 2)) >> UInt8(6 - ((m & 3) << 1))) & 3
                            if v == 3 { v = try rd(s); s += 1 }
                            if d + m < deltas.count { deltas[d + m] = v }
                        }
                    case 4:
                        let sb = s; s += 8
                        for m in 0..<16 {
                            var v = (try rd(sb + (m >> 1)) >> UInt8(4 - ((m & 1) << 2))) & 0x0f
                            if v == 0x0f { v = try rd(s); s += 1 }
                            if d + m < deltas.count { deltas[d + m] = v }
                        }
                    default:
                        for m in 0..<16 { let v = try rd(s + m); if d + m < deltas.count { deltas[d + m] = v } }
                        s += 16
                    }
                }
            }

            for e in 0..<n {
                let dst = (base + e) * byteStride
                var g = 0
                while g < byteStride {
                    let cm = version == 0 ? 0 : Int(channels[g >> 2] & 3)
                    if cm == 0 {
                        for b in g..<(g + 4) {
                            let delta = dezig(UInt32(deltas[b * n + e]))
                            let t = UInt8(truncatingIfNeeded: UInt32(temp[b]) &+ delta)
                            temp[b] = t; target[dst + b] = t
                        }
                    } else if cm == 1 {
                        var b = g
                        while b < g + 4 {
                            let delta = dezig(UInt32(deltas[b * n + e]) | (UInt32(deltas[(b + 1) * n + e]) << 8))
                            let t = (UInt32(temp[b]) | (UInt32(temp[b + 1]) << 8)) &+ delta
                            temp[b] = UInt8(t & 0xff); temp[b + 1] = UInt8((t >> 8) & 0xff)
                            target[dst + b] = temp[b]; target[dst + b + 1] = temp[b + 1]
                            b += 2
                        }
                    } else if cm == 2 {
                        let b = g
                        let delta = UInt32(deltas[b * n + e]) | (UInt32(deltas[(b + 1) * n + e]) << 8)
                            | (UInt32(deltas[(b + 2) * n + e]) << 16) | (UInt32(deltas[(b + 3) * n + e]) << 24)
                        var t = UInt32(temp[b]) | (UInt32(temp[b + 1]) << 8) | (UInt32(temp[b + 2]) << 16) | (UInt32(temp[b + 3]) << 24)
                        let rot = UInt32(channels[g >> 2] >> 4)
                        let r = rot == 0 ? delta : ((delta >> rot) | (delta << (32 - rot)))
                        t ^= r
                        for k in 0..<4 { temp[b + k] = UInt8((t >> UInt32(8 * k)) & 0xff); target[dst + b + k] = temp[b + k] }
                    } else {
                        throw MeshoptError.bad("channel 3")
                    }
                    g += 4
                }
            }
            base += maxBlock
        }

        try applyFilter(&target, elementCount, byteStride, filter)
    }

    static func applyFilter(_ t: inout [UInt8], _ count: Int, _ stride: Int, _ filter: String?) throws {
        guard let filter, filter != "NONE" else { return }
        t.withUnsafeMutableBytes { raw in
            switch filter {
            case "OCTAHEDRAL":
                let maxInt = stride == 4 ? 127.0 : 32767.0
                func get(_ i: Int) -> Double {
                    stride == 4 ? Double(raw.load(fromByteOffset: i, as: Int8.self))
                                : Double(raw.loadUnaligned(fromByteOffset: i * 2, as: Int16.self))
                }
                func set(_ i: Int, _ v: Double) {
                    if stride == 4 { raw.storeBytes(of: Int8(clamping: Int(v.rounded())), toByteOffset: i, as: Int8.self) }
                    else { raw.storeBytes(of: Int16(clamping: Int(v.rounded())), toByteOffset: i * 2, as: Int16.self) }
                }
                for e in 0..<count {
                    let i = e * 4
                    let one = get(i + 2)
                    var x = get(i) / one, y = get(i + 1) / one
                    let z = 1.0 - abs(x) - abs(y)
                    let tt = max(-z, 0)
                    x -= x >= 0 ? tt : -tt
                    y -= y >= 0 ? tt : -tt
                    let h = maxInt / (x * x + y * y + z * z).squareRoot()
                    set(i, x * h); set(i + 1, y * h); set(i + 2, z * h)
                }
            case "QUATERNION":
                for e in 0..<count {
                    let o = e * 8
                    func g(_ k: Int) -> Int16 { raw.loadUnaligned(fromByteOffset: o + k * 2, as: Int16.self) }
                    let w0 = Int(g(3))
                    let maxC = w0 & 3
                    let sc = 0.7071067811865476 / Double(w0 | 3)
                    let x = Double(g(0)) * sc, y = Double(g(1)) * sc, z = Double(g(2)) * sc
                    let w = max(0, 1 - x * x - y * y - z * z).squareRoot()
                    func st(_ k: Int, _ v: Double) {
                        raw.storeBytes(of: Int16(clamping: Int((v * 32767).rounded())), toByteOffset: o + k * 2, as: Int16.self)
                    }
                    st((maxC + 1) % 4, x); st((maxC + 2) % 4, y); st((maxC + 3) % 4, z); st(maxC, w)
                }
            case "EXPONENTIAL":
                for i in 0..<(count * stride / 4) {
                    let v = raw.loadUnaligned(fromByteOffset: i * 4, as: Int32.self)
                    let ex = v >> 24
                    let mant = (v << 8) >> 8
                    let f = Float(sign: .plus, exponent: Int(ex), significand: 1) * Float(mant)
                    raw.storeBytes(of: f, toByteOffset: i * 4, as: Float.self)
                }
            case "COLOR":
                let maxInt = Double((1 << (stride * 2)) - 1)
                for e in 0..<count {
                    func gu(_ k: Int) -> Int { stride == 4 ? Int(raw.load(fromByteOffset: e * 4 + k, as: UInt8.self))
                                                           : Int(raw.loadUnaligned(fromByteOffset: (e * 4 + k) * 2, as: UInt16.self)) }
                    func gs(_ k: Int) -> Int { stride == 4 ? Int(raw.load(fromByteOffset: e * 4 + k, as: Int8.self))
                                                           : Int(raw.loadUnaligned(fromByteOffset: (e * 4 + k) * 2, as: Int16.self)) }
                    func su(_ k: Int, _ v: Double) {
                        let iv = Int(v.rounded())
                        if stride == 4 { raw.storeBytes(of: UInt8(truncatingIfNeeded: iv), toByteOffset: e * 4 + k, as: UInt8.self) }
                        else { raw.storeBytes(of: UInt16(truncatingIfNeeded: iv), toByteOffset: (e * 4 + k) * 2, as: UInt16.self) }
                    }
                    let y = gu(0), co = gs(1), cg = gs(2), aIn = gu(3)
                    let alphaBit = aIn == 0 ? -1 : (Int.bitWidth - 1 - aIn.leadingZeroBitCount)
                    let asv = (1 << (alphaBit + 1)) - 1
                    var a = aIn & (asv >> 1)
                    a = (a << 1) | (a & 1)
                    let ss = asv == 0 ? 0 : maxInt / Double(asv)
                    su(0, Double(y + co - cg) * ss); su(1, Double(y + cg) * ss)
                    su(2, Double(y - co - cg) * ss); su(3, Double(a) * ss)
                }
            default: break
            }
        }
    }

    // MARK: index codec
    static func triangles(_ target: inout [UInt8], _ count: Int, _ stride: Int, _ src: [UInt8]) throws {
        guard src.first.map({ $0 & 0xf0 }) == 0xe0, count % 3 == 0 else { throw MeshoptError.bad("index header") }
        let triCount = count / 3
        var codeOffs = 1
        var dataOffs = 1 + triCount
        let codeaux = src.count - 16
        guard codeaux >= dataOffs else { throw MeshoptError.bad("index size") }
        var next: UInt32 = 0, last: UInt32 = 0
        var edge = [UInt32](repeating: 0, count: 32), eOff = 0
        var vert = [UInt32](repeating: 0, count: 16), vOff = 0
        func readE(_ n: Int) -> UInt32 { edge[(eOff - 1 - n) & 31] }
        func readV(_ n: Int) -> UInt32 { vert[(vOff - 1 - n) & 15] }
        func pushE(_ v: UInt32) { edge[eOff] = v; eOff = (eOff + 1) & 31 }
        func pushV(_ v: UInt32) { vert[vOff] = v; vOff = (vOff + 1) & 15 }
        func leb() throws -> UInt32 {
            var n: UInt32 = 0, sh: UInt32 = 0
            while true {
                guard dataOffs < src.count else { throw MeshoptError.bad("leb") }
                let b = src[dataOffs]; dataOffs += 1
                n |= UInt32(b & 0x7f) << sh
                if b < 0x80 { return n }
                sh += 7
            }
        }
        func dec(_ v: UInt32) -> UInt32 { last = last &+ dezig(v); return last }

        var out = [UInt32](); out.reserveCapacity(count)
        for _ in 0..<triCount {
            let code = src[codeOffs]; codeOffs += 1
            let b0 = Int(code >> 4), b1 = Int(code & 0x0f)
            if b0 < 0x0f {
                let a = readE(b0 << 1), b = readE((b0 << 1) + 1)
                var c: UInt32
                if b1 == 0 { c = next; next &+= 1; pushV(c) }
                else if b1 < 0x0d { c = readV(b1) }
                else if b1 == 0x0d { last = last &- 1; c = last; pushV(c) }
                else if b1 == 0x0e { last = last &+ 1; c = last; pushV(c) }
                else { c = dec(try leb()); pushV(c) }
                pushE(b); pushE(c); pushE(c); pushE(a)
                out += [a, b, c]
            } else {
                var a: UInt32, b: UInt32, c: UInt32
                if b1 < 0x0e {
                    let e = src[codeaux + b1]
                    let z = Int(e >> 4), w = Int(e & 0x0f)
                    a = next; next &+= 1
                    if z == 0 { b = next; next &+= 1 } else { b = readV(z - 1) }
                    if w == 0 { c = next; next &+= 1 } else { c = readV(w - 1) }
                    pushV(a)
                    if z == 0 { pushV(b) }
                    if w == 0 { pushV(c) }
                } else {
                    guard dataOffs < src.count else { throw MeshoptError.bad("index data") }
                    let e = src[dataOffs]; dataOffs += 1
                    if e == 0 { next = 0 }
                    let z = Int(e >> 4), w = Int(e & 0x0f)
                    if b1 == 0x0e { a = next; next &+= 1 } else { a = dec(try leb()) }
                    if z == 0 { b = next; next &+= 1 } else if z == 0x0f { b = dec(try leb()) } else { b = readV(z - 1) }
                    if w == 0 { c = next; next &+= 1 } else if w == 0x0f { c = dec(try leb()) } else { c = readV(w - 1) }
                    pushV(a)
                    if z == 0 || z == 0x0f { pushV(b) }
                    if w == 0 || w == 0x0f { pushV(c) }
                }
                pushE(a); pushE(b); pushE(b); pushE(c); pushE(c); pushE(a)
                out += [a, b, c]
            }
        }
        store(out, &target, stride)
    }

    static func sequence(_ target: inout [UInt8], _ count: Int, _ stride: Int, _ src: [UInt8]) throws {
        guard src.first.map({ $0 & 0xf0 }) == 0xd0 else { throw MeshoptError.bad("seq header") }
        var d = 1
        var last: [UInt32] = [0, 0]
        var out = [UInt32](); out.reserveCapacity(count)
        for _ in 0..<count {
            var n: UInt32 = 0, sh: UInt32 = 0
            while true {
                guard d < src.count else { throw MeshoptError.bad("seq") }
                let b = src[d]; d += 1
                n |= UInt32(b & 0x7f) << sh
                if b < 0x80 { break }
                sh += 7
            }
            let k = Int(n & 1)
            last[k] = last[k] &+ dezig(n >> 1)
            out.append(last[k])
        }
        store(out, &target, stride)
    }

    private static func store(_ v: [UInt32], _ t: inout [UInt8], _ stride: Int) {
        t.withUnsafeMutableBytes { raw in
            for (i, x) in v.enumerated() {
                if stride == 2 { raw.storeBytes(of: UInt16(truncatingIfNeeded: x), toByteOffset: i * 2, as: UInt16.self) }
                else { raw.storeBytes(of: x, toByteOffset: i * 4, as: UInt32.self) }
            }
        }
    }
}
