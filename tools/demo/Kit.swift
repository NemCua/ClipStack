// Khuôn dựng video hướng dẫn: nền, phím bấm, phụ đề, các mảnh giao diện dùng chung.
// Mỗi video chỉ cần khai báo một Demo trong Scenes.swift.
import AppKit

let W = 1920, H = 1080, FPS = 60
var C: CGContext!   // ngữ cảnh vẽ hiện tại (gốc toạ độ góc trên trái)

// MARK: thời gian & nội suy
func clamp(_ x: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(max(x, a), b) }
func prog(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
func ease(_ x: Double) -> Double { x < 0.5 ? 4 * x * x * x : 1 - pow(-2 * x + 2, 3) / 2 }
func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
func spring(_ x: Double) -> Double { x >= 1 ? 1 : 1 - pow(2, -9 * x) * cos(x * 10) }
func lerp(_ a: Double, _ b: Double, _ x: Double) -> Double { a + (b - a) * x }
func lerpP(_ a: CGPoint, _ b: CGPoint, _ x: Double) -> CGPoint { CGPoint(x: lerp(a.x, b.x, x), y: lerp(a.y, b.y, x)) }
/// Đi qua nhiều điểm theo các mốc thời gian: [(t, điểm)]
func path(_ t: Double, _ pts: [(Double, CGPoint)]) -> CGPoint {
    guard let f = pts.first else { return .zero }
    if t <= f.0 { return f.1 }
    for i in 1..<pts.count where t <= pts[i].0 {
        return lerpP(pts[i - 1].1, pts[i].1, ease(prog(t, pts[i - 1].0, pts[i].0)))
    }
    return pts.last!.1
}

// MARK: màu
func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
func hex(_ v: Int, _ a: Double = 1) -> CGColor {
    rgb(Double((v >> 16) & 255) / 255, Double((v >> 8) & 255) / 255, Double(v & 255) / 255, a)
}
func ns(_ c: CGColor) -> NSColor { NSColor(cgColor: c)! }
let accent = hex(0x7B5CFA)
let white = rgb(1, 1, 1), ink = rgb(0.13, 0.13, 0.16), grey = rgb(0.6, 0.6, 0.65), green = hex(0x34C759)
let orange = hex(0xFF9F0A)
func accentA(_ a: Double) -> CGColor { accent.copy(alpha: a)! }

// MARK: chữ & hình
@discardableResult
func text(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight = .regular,
          _ color: CGColor = white, alpha: Double = 1, align: Int = 0, mono: Bool = false) -> CGSize {
    let f = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    let a = NSAttributedString(string: s, attributes: [.font: f, .foregroundColor: ns(color.copy(alpha: color.alpha * alpha)!)])
    let sz = a.size()
    a.draw(at: CGPoint(x: x - (align == 0 ? 0 : align == 1 ? sz.width / 2 : sz.width), y: y))
    return sz
}
func textW(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight = .regular) -> CGFloat {
    NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).size().width
}
func rr(_ r: CGRect, _ rad: CGFloat) { C.addPath(CGPath(roundedRect: r, cornerWidth: rad, cornerHeight: rad, transform: nil)) }
func fillRR(_ r: CGRect, _ rad: CGFloat, _ col: CGColor) { rr(r, rad); C.setFillColor(col); C.fillPath() }
func strokeRR(_ r: CGRect, _ rad: CGFloat, _ col: CGColor, _ w: CGFloat = 1.5) {
    rr(r, rad); C.setStrokeColor(col); C.setLineWidth(w); C.strokePath()
}
func circle(_ p: CGPoint, _ r: CGFloat, _ col: CGColor) {
    C.setFillColor(col); C.fillEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
}
/// Biểu tượng SF Symbols
func sym(_ name: String, _ r: CGRect, _ col: CGColor, alpha: Double = 1) {
    guard let img = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
        .withSymbolConfiguration(.init(pointSize: r.height, weight: .medium).applying(.init(paletteColors: [ns(col)]))) else { return }
    let s = img.size, k = min(r.width / s.width, r.height / s.height)
    let d = CGRect(x: r.midX - s.width * k / 2, y: r.midY - s.height * k / 2, width: s.width * k, height: s.height * k)
    img.draw(in: d, from: .zero, operation: .sourceOver, fraction: alpha, respectFlipped: true, hints: nil)
}
/// Chạy khối vẽ với độ mờ + phóng to kiểu "bật ra" quanh tâm r
func pop(_ t: Double, _ t0: Double, _ r: CGRect, out: Double = .infinity, _ body: () -> Void) {
    guard t >= t0 else { return }
    let s = spring(prog(t, t0, t0 + 0.55)), a = easeOut(prog(t, t0, t0 + 0.2)) * (out.isFinite ? 1 - prog(t, out, out + 0.25) : 1)
    guard a > 0 else { return }
    C.saveGState(); C.setAlpha(a)
    C.translateBy(x: r.midX, y: r.midY); C.scaleBy(x: 0.86 + 0.14 * s, y: 0.86 + 0.14 * s)
    C.translateBy(x: -r.midX, y: -r.midY)
    body()
    C.restoreGState()
}
func faded(_ a: Double, _ body: () -> Void) {
    guard a > 0 else { return }
    C.saveGState(); C.setAlpha(a); body(); C.restoreGState()
}

// MARK: mảnh giao diện
func lights(_ x: CGFloat, _ y: CGFloat, _ d: CGFloat = 15) {
    for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
        C.setFillColor(hex(c)); C.fillEllipse(in: CGRect(x: x + CGFloat(i) * (d + 10), y: y, width: d, height: d))
    }
}
/// Cửa sổ macOS; trả về vùng nội dung
@discardableResult
func window(_ r: CGRect, _ title: String, dark: Bool = true, body: CGColor? = nil) -> CGRect {
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 24), blur: 60, color: rgb(0, 0, 0, 0.5))
    fillRR(r, 16, dark ? rgb(0.17, 0.17, 0.19) : rgb(0.93, 0.93, 0.94)); C.restoreGState()
    strokeRR(r, 16, rgb(1, 1, 1, dark ? 0.12 : 0.5))
    lights(r.minX + 20, r.minY + 18)
    text(title, r.midX, r.minY + 14, 17, .semibold, dark ? rgb(0.85, 0.85, 0.88) : ink, align: 1)
    let content = CGRect(x: r.minX, y: r.minY + 50, width: r.width, height: r.height - 50)
    if let body {
        C.saveGState(); rr(r, 16); C.clip(); C.setFillColor(body); C.fill(content); C.restoreGState()
    }
    return content
}
/// Thẻ nổi tối (kiểu bảng của ClipStack)
func card(_ r: CGRect, rad: CGFloat = 18) {
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 28), blur: 70, color: rgb(0, 0, 0, 0.55))
    fillRR(r, rad, rgb(0.2, 0.2, 0.23, 0.97)); C.restoreGState()
    strokeRR(r, rad, rgb(1, 1, 1, 0.14))
}
func button(_ r: CGRect, _ label: String, primary: Bool = false, pressed: Bool = false, symbol: String? = nil, color: CGColor? = nil) {
    let base = color ?? (primary ? accent : rgb(1, 1, 1, 0.14))
    fillRR(r, r.height / 2 > 20 ? 12 : 9, pressed ? base.copy(alpha: base.alpha * 0.6)! : base)
    var x = r.midX
    if let symbol {
        let w = textW(label, r.height * 0.46, .semibold) + r.height * 0.55
        sym(symbol, CGRect(x: r.midX - w / 2, y: r.minY + r.height * 0.24, width: r.height * 0.5, height: r.height * 0.5), white)
        x += r.height * 0.3
    }
    text(label, x, r.minY + r.height * 0.2, r.height * 0.46, .semibold, align: 1)
}
func bar(_ r: CGRect, _ f: Double, _ col: CGColor = accent) {
    fillRR(r, r.height / 2, rgb(1, 1, 1, 0.12))
    fillRR(CGRect(x: r.minX, y: r.minY, width: max(r.height, r.width * CGFloat(clamp(f))), height: r.height), r.height / 2, col)
}
func arrow(_ p: CGPoint, pressed: Bool = false, alpha: Double = 1) {
    faded(alpha) {
        C.translateBy(x: p.x, y: p.y); let k: CGFloat = pressed ? 1.4 : 1.6; C.scaleBy(x: k, y: k)
        let g = CGMutablePath()
        g.addLines(between: [CGPoint(x: 0, y: 0), CGPoint(x: 0, y: 22), CGPoint(x: 6, y: 17), CGPoint(x: 10, y: 26),
                             CGPoint(x: 14, y: 24), CGPoint(x: 10, y: 15), CGPoint(x: 17, y: 15)])
        g.closeSubpath()
        C.addPath(g); C.setFillColor(rgb(0, 0, 0)); C.fillPath()
        C.addPath(g); C.setStrokeColor(white); C.setLineWidth(1.5); C.strokePath()
    }
}
/// Con trỏ đi theo các mốc rồi bấm lúc `click`
func cursor(_ t: Double, _ pts: [(Double, CGPoint)], click: Double? = nil, show: (Double, Double)) {
    guard t >= show.0, t < show.1 + 0.25 else { return }
    let p = path(t, pts)
    if let click, t >= click { ripple(p, prog(t, click, click + 0.45)) }
    arrow(p, pressed: click.map { t >= $0 && t < $0 + 0.15 } ?? false,
          alpha: easeOut(prog(t, show.0, show.0 + 0.2)) * (1 - prog(t, show.1, show.1 + 0.25)))
}
func ripple(_ p: CGPoint, _ q: Double) {
    guard q > 0, q < 1 else { return }
    let r = 10 + 44 * q
    C.setStrokeColor(accentA(1 - q)); C.setLineWidth(3)
    C.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
}
func crosshair(_ p: CGPoint, label: String?, ring: Double = 0) {
    for (col, w) in [(rgb(0, 0, 0, 0.85), 7.0), (white, 3.0)] {
        C.setStrokeColor(col); C.setLineWidth(w)
        C.move(to: CGPoint(x: p.x - 30, y: p.y)); C.addLine(to: CGPoint(x: p.x + 30, y: p.y))
        C.move(to: CGPoint(x: p.x, y: p.y - 30)); C.addLine(to: CGPoint(x: p.x, y: p.y + 30)); C.strokePath()
    }
    if ring > 0 {
        for k in 0..<2 {
            let q = (ring + Double(k) * 0.5).truncatingRemainder(dividingBy: 1), r = 18 + 50 * q
            C.setStrokeColor(accentA(0.9 * (1 - q))); C.setLineWidth(4)
            C.strokeEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
        }
    }
    if let label {
        let w = textW(label, 20, .semibold) + 24
        fillRR(CGRect(x: p.x + 20, y: p.y + 18, width: w, height: 34), 8, rgb(0, 0, 0, 0.75))
        text(label, p.x + 32, p.y + 23, 20, .semibold, mono: true)
    }
}
/// Kéo chọn vùng màn hình như screencapture -i: di chuyển tới a (t0…t0+0.7), kéo tới b (t0+1.05…t0+2.05), chớp lúc t0+2.1
func selectRegion(_ t: Double, _ t0: Double, from: CGPoint, _ a: CGPoint, _ b: CGPoint) {
    let t1 = t0 + 1.05, t2 = t0 + 2.05, flash = t0 + 2.1
    if t >= t0, t < flash {
        faded(easeOut(prog(t, t0, t0 + 0.2))) {
            if t < t1 {
                let p = lerpP(from, a, ease(prog(t, t0, t0 + 0.7)))
                crosshair(p, label: "\(Int(p.x))  \(Int(p.y))", ring: t > t0 + 0.65 ? (t - t0 - 0.65) / 0.6 : 0)
            } else {
                let p = lerpP(a, b, ease(prog(t, t1, t2)))
                let r = CGRect(x: a.x, y: a.y, width: p.x - a.x, height: p.y - a.y)
                C.setFillColor(rgb(0.5, 0.5, 0.55, 0.28)); C.fill(r)
                C.setStrokeColor(white); C.setLineWidth(2); C.stroke(r)
                crosshair(p, label: "\(Int(r.width)) × \(Int(r.height))")
            }
        }
    }
    if t >= flash, t < flash + 0.3 {
        C.setFillColor(rgb(1, 1, 1, 0.35 * (1 - prog(t, flash, flash + 0.3)))); C.fill(CGRect(x: 0, y: 0, width: W, height: H))
    }
}
/// Chip phím nhỏ (vd "↓", "⏎") hiện cạnh vật thể khi bấm
func keyChip(_ s: String, _ x: CGFloat, _ y: CGFloat, _ t: Double, _ at: Double) {
    let a = prog(t, at - 0.05, at + 0.05) * (1 - prog(t, at + 0.45, at + 0.6))
    guard a > 0 else { return }
    faded(a) {
        let w = max(64, textW(s, 30, .semibold) + 36)
        let down = t < at + 0.15
        let r = CGRect(x: x - w / 2, y: y + (down ? 4 : 0), width: w, height: 60)
        fillRR(r.offsetBy(dx: 0, dy: down ? 2 : 6), 14, rgb(0.55, 0.55, 0.6))
        fillRR(r, 14, down ? rgb(0.86, 0.82, 1) : rgb(0.96, 0.96, 0.98))
        text(s, r.midX, r.minY + 12, 30, .semibold, down ? accent : ink, align: 1)
    }
}
func toast(_ s: String, _ t: Double, _ t0: Double, symbol: String = "checkmark.circle.fill", col: CGColor = green, y: CGFloat = 820, until: Double = .infinity) {
    let w = textW(s, 28, .semibold) + 110
    let r = CGRect(x: (CGFloat(W) - w) / 2, y: y, width: w, height: 72)
    pop(t, t0, r, out: until) {
        card(r, rad: 36)
        sym(symbol, CGRect(x: r.minX + 26, y: r.minY + 18, width: 36, height: 36), col)
        text(s, r.minX + 76, r.minY + 19, 28, .semibold)
    }
}
/// Cửa sổ giấy sáng với các dòng chữ
func paper(_ r: CGRect, _ title: String, _ lines: [String], size: CGFloat = 30, top: CGFloat = 50) -> CGRect {
    let c = window(r, title, dark: false, body: rgb(0.99, 0.99, 0.98))
    for (i, l) in lines.enumerated() { text(l, c.minX + 50, c.minY + top + CGFloat(i) * size * 1.7, size, i == 0 ? .bold : .regular, ink) }
    return c
}

/// Mã QR giả (đủ giống để minh hoạ)
func qrCode(_ q: CGRect, seed s0: UInt64 = 42, pad: CGFloat = 24) {
    fillRR(q.insetBy(dx: -pad, dy: -pad), pad * 0.8, white)
    var seed = s0
    let n = 25, s = q.width / CGFloat(n), dark = rgb(0.05, 0.05, 0.1)
    C.setFillColor(dark)
    let finders = [(0, 0), (n - 7, 0), (0, n - 7)]
    for y in 0..<n { for x in 0..<n {
        seed = seed &* 6364136223846793005 &+ 1442695040888963407
        if finders.contains(where: { x >= $0.0 && x < $0.0 + 7 && y >= $0.1 && y < $0.1 + 7 }) { continue }
        if seed >> 60 & 1 == 1 { C.fill(CGRect(x: q.minX + CGFloat(x) * s, y: q.minY + CGFloat(y) * s, width: s, height: s)) }
    } }
    for (fx, fy) in finders {
        let o = CGRect(x: q.minX + CGFloat(fx) * s, y: q.minY + CGFloat(fy) * s, width: 7 * s, height: 7 * s)
        C.setFillColor(dark); C.fill(o); C.setFillColor(white); C.fill(o.insetBy(dx: s, dy: s))
        C.setFillColor(dark); C.fill(o.insetBy(dx: 2 * s, dy: 2 * s))
    }
}
/// Menu chuột phải kiểu macOS. "-" = đường kẻ, mục kết thúc bằng " ▸" có menu con. Trả về khung từng mục.
@discardableResult
func contextMenu(_ x: CGFloat, _ y: CGFloat, _ items: [String], hi: Int? = nil, width: CGFloat = 380) -> [CGRect] {
    let rowH: CGFloat = 40, sepH: CGFloat = 14
    let h = items.reduce(16) { $0 + ($1 == "-" ? sepH : rowH) }
    let r = CGRect(x: x, y: y, width: width, height: h)
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 14), blur: 40, color: rgb(0, 0, 0, 0.45))
    fillRR(r, 12, rgb(0.24, 0.24, 0.27, 0.98)); C.restoreGState()
    strokeRR(r, 12, rgb(1, 1, 1, 0.15), 1)
    var yy = y + 8, rects: [CGRect] = []
    for (i, it) in items.enumerated() {
        if it == "-" {
            C.setFillColor(rgb(1, 1, 1, 0.12)); C.fill(CGRect(x: x + 14, y: yy + sepH / 2, width: width - 28, height: 1.5))
            rects.append(.zero); yy += sepH; continue
        }
        let row = CGRect(x: x + 6, y: yy, width: width - 12, height: rowH)
        if i == hi { fillRR(row, 7, accent) }
        let sub = it.hasSuffix(" ▸")
        text(sub ? String(it.dropLast(2)) : it, row.minX + 16, row.minY + 8, 20, .regular)
        if sub { text("›", row.maxX - 16, row.minY + 4, 24, .semibold, rgb(1, 1, 1, 0.7), align: 2) }
        rects.append(row); yy += rowH
    }
    return rects
}
/// Biểu tượng file / thư mục kiểu Finder (lưới icon)
func fileIcon(_ name: String, _ x: CGFloat, _ y: CGFloat, selected: Bool = false, alpha: Double = 1) {
    faded(alpha) {
        let folder = !name.contains(".")
        let ext = (name as NSString).pathExtension.lowercased()
        if selected { fillRR(CGRect(x: x - 6, y: y - 6, width: 132, height: 112), 12, rgb(1, 1, 1, 0.14)) }
        let sy = ["zip": "doc.zipper", "pdf": "doc.richtext.fill", "png": "photo.fill", "jpg": "photo.fill", "mov": "film.fill",
                  "md": "doc.text.fill", "txt": "doc.text.fill", "docx": "doc.fill"][ext] ?? "doc.fill"
        let col = folder ? hex(0x5AC8FA) : ext == "pdf" ? hex(0xFF6B5E) : ext == "docx" ? hex(0x4C8DFF) : ext == "zip" ? hex(0xC9A86A)
            : ext == "png" || ext == "jpg" ? hex(0x7BD389) : rgb(0.88, 0.88, 0.92)
        sym(folder ? "folder.fill" : sy, CGRect(x: x + 10, y: y, width: 100, height: 92), col)
        let w = textW(name, 17) + 16
        if selected { fillRR(CGRect(x: x + 60 - w / 2, y: y + 104, width: w, height: 26), 6, accent) }
        text(name, x + 60, y + 106, 17, .regular, white, align: 1)
    }
}

// MARK: nền desktop
func desktop(_ app: String) {
    let g = CGGradient(colorsSpace: nil, colors: [rgb(0.10, 0.09, 0.22), rgb(0.20, 0.16, 0.42), rgb(0.08, 0.20, 0.38)] as CFArray,
                       locations: [0, 0.55, 1])!
    C.drawLinearGradient(g, start: .zero, end: CGPoint(x: W, y: H), options: [])
    for (x, y, r, col) in [(300.0, 900.0, 520.0, rgb(0.55, 0.35, 1, 0.25)), (1650, 200, 600, rgb(0.2, 0.5, 1, 0.22))] {
        let rg = CGGradient(colorsSpace: nil, colors: [col, rgb(0, 0, 0, 0)] as CFArray, locations: [0, 1])!
        C.drawRadialGradient(rg, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
    }
    C.setFillColor(rgb(0, 0, 0, 0.28)); C.fill(CGRect(x: 0, y: 0, width: W, height: 38))
    var x: CGFloat = 28
    for (i, m) in [app, "Tệp", "Sửa", "Hiển thị", "Cửa sổ"].enumerated() { x += text(m, x, 8, 17, i == 0 ? .bold : .regular).width + 26 }
    text("📋", CGFloat(W) - 210, 6, 18)
    text("T6 11 thg 12  09:41", CGFloat(W) - 175, 8, 17)
}

// MARK: phím lớn
let keyNames: [Character: (String, CGFloat)] = ["⇧": ("shift", 250), "⌘": ("command", 220), "⌥": ("option", 210), "⌃": ("control", 220)]
func bigKeys(_ combo: String, _ t: Double) {
    let ks = Array(combo)
    let downs: [Double] = ks.count == 3 ? [1.0, 1.6, 2.2] : ks.count == 2 ? [1.3, 1.9] : [1.6]
    let release = 3.0
    let appear = easeOut(prog(t, 0.3, 0.8)), leave = ease(prog(t, 3.2, 3.6)), alpha = appear * (1 - leave)
    guard alpha > 0 else { return }
    let gap: CGFloat = 70, kh: CGFloat = 160
    let ws = ks.map { keyNames[$0]?.1 ?? 160 }
    let total = ws.reduce(0, +) + gap * CGFloat(ks.count - 1)
    var x = (CGFloat(W) - total) / 2
    let y0 = 800 + CGFloat((1 - appear) * 60 + leave * 60)
    faded(alpha) {
        fillRR(CGRect(x: x - 50, y: y0 - 34, width: total + 100, height: kh + 70), 34, rgb(0, 0, 0, 0.32))
        for (i, k) in ks.enumerated() {
            let press = t >= downs[i] && t < release
            let p = press ? easeOut(prog(t, downs[i], downs[i] + 0.08)) : (t >= release ? 1 - easeOut(prog(t, release, release + 0.12)) : 0)
            let d: CGFloat = 12, w = ws[i]
            let r = CGRect(x: x, y: y0 + CGFloat(p) * d * 0.8, width: w, height: kh - d)
            fillRR(CGRect(x: x, y: y0 + d, width: w, height: kh - d), 24, rgb(0.55, 0.55, 0.6))
            C.saveGState()
            if p > 0 { C.setShadow(offset: .zero, blur: 50 * p, color: accentA(0.9 * p)) }
            fillRR(r, 24, rgb(lerp(0.96, 0.86, p), lerp(0.96, 0.82, p), lerp(0.98, 1, p)))
            C.restoreGState()
            strokeRR(r, 24, press ? accentA(0.9) : rgb(1, 1, 1, 0.9), press ? 4 : 2)
            let gc = press ? accent : rgb(0.2, 0.2, 0.2)
            if let (name, _) = keyNames[k] {
                text(String(k), r.minX + 26, r.minY + 14, 50, .medium, gc)
                text(name, r.maxX - 22, r.maxY - 46, 26, .medium, gc, align: 2)
            } else {
                text(String(k), r.midX, r.minY + 22, 78, .semibold, gc, align: 1)
            }
            if i < ks.count - 1 { text("+", x + w + gap / 2, y0 + 36, 54, .light, rgb(1, 1, 1, 0.8), align: 1) }
            x += w + gap
        }
    }
}
func spoken(_ combo: String) -> String {
    combo.map { c in keyNames[c].map { "\(c) \($0.0)" } ?? String(c) }.joined(separator: " + ")
}

// MARK: khai báo video
struct Demo {
    let id: String, title: String, keys: String
    var app = "Finder"
    var pre = ""                 // chữ trước "nhấn …" ở bước 1, vd "Bôi đen chữ rồi"
    let steps: [String]          // bước 2 và 3
    var mid = 5.8                // lúc chuyển từ bước 2 sang 3
    var times: [Double] = []     // nếu có: mốc bắt đầu của từng dòng phụ đề (bước 1 trở đi), dùng cho video nhiều bước
    var dur = 9.5
    let draw: (Double) -> Void   // vẽ cảnh (sau nền, trước phím)
}

func subtitle(_ s: String, _ a: Double) {
    faded(a) {
        let w = textW(s, 30, .semibold)
        let r = CGRect(x: (CGFloat(W) - w) / 2 - 34, y: 1000, width: w + 68, height: 56)
        fillRR(r, 28, rgb(0, 0, 0, 0.55)); text(s, r.minX + 34, r.minY + 11, 30, .semibold)
    }
}

func render(_ d: Demo, to out: String) throws {
    let ff = Process()
    ff.executableURL = URL(fileURLWithPath: "/opt/homebrew/bin/ffmpeg")
    ff.arguments = ["-y", "-loglevel", "error", "-f", "rawvideo", "-pix_fmt", "bgra", "-s", "\(W)x\(H)", "-r", "\(FPS)", "-i", "-",
                    "-threads", "2", "-c:v", "libx264", "-preset", "slow", "-crf", "20", "-pix_fmt", "yuv420p", "-movflags", "+faststart", out]
    let pipe = Pipe(); ff.standardInput = pipe
    try ff.run()
    let ctx = CGContext(data: nil, width: W, height: H, bitsPerComponent: 8, bytesPerRow: W * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
    ctx.translateBy(x: 0, y: CGFloat(H)); ctx.scaleBy(x: 1, y: -1)
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    C = ctx
    var texts: [String] = []
    if !d.keys.isEmpty { texts.append((d.pre.isEmpty ? "Nhấn " : d.pre + " nhấn ") + spoken(d.keys)) }
    else if !d.pre.isEmpty { texts.append(d.pre) }
    texts += d.steps
    let starts = d.times.isEmpty ? [0.4, 3.4, d.mid] : d.times
    var subs: [(Double, Double, String)] = []
    for (i, s) in texts.enumerated() where i < starts.count {
        subs.append((starts[i], i + 1 < starts.count && i + 1 < texts.count ? starts[i + 1] - 0.1 : d.dur, "\(i + 1)  " + s))
    }
    for f in 0..<Int(d.dur * Double(FPS)) {
        let t = Double(f) / Double(FPS)
        ctx.saveGState()
        desktop(d.app)
        let ta = easeOut(prog(t, 0.2, 0.7)) * (1 - prog(t, d.dur - 0.6, d.dur - 0.1))
        d.draw(t)
        if !d.title.isEmpty {
            text(d.title, 60, 62, 40, .bold, alpha: ta)
            text(d.keys.isEmpty ? "ClipStack" : "ClipStack · " + d.keys, 62, 114, 24, .medium, rgb(1, 1, 1, 0.65), alpha: ta)
        }
        if !d.keys.isEmpty { bigKeys(d.keys, t) }
        for (a0, a1, s) in subs { subtitle(s, easeOut(prog(t, a0, a0 + 0.35)) * (1 - prog(t, a1 - 0.25, a1))) }
        let fade = max(1 - prog(t, 0, 0.4), prog(t, d.dur - 0.4, d.dur))
        if fade > 0 { ctx.setFillColor(rgb(0, 0, 0, fade)); ctx.fill(CGRect(x: 0, y: 0, width: W, height: H)) }
        ctx.restoreGState()
        pipe.fileHandleForWriting.write(Data(bytes: ctx.data!, count: W * H * 4))
    }
    try pipe.fileHandleForWriting.close()
    ff.waitUntilExit()
}

// MARK: chạy: demo <id> <file.mp4> | demo --list | demo --still <id> <giây> <file.png>
@main struct Main {
    static func main() throws {
        let a = CommandLine.arguments
        // demos2 (Scenes2.swift) thay cho bản cùng id trong demos
        let all = demos.filter { d in !demos2.contains { $0.id == d.id } } + demos2
        if a.count > 1, a[1] == "--list" { print(all.map(\.id).joined(separator: "\n")); return }
        guard a.count > 2, let d = all.first(where: { $0.id == a[1] }) else {
            print("dùng: demo <id> <out.mp4>  |  demo --list"); exit(1)
        }
        try render(d, to: a[2])
        print("✓ \(d.id)")
    }
}
