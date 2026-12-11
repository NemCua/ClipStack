// Mỗi phím tắt = một Demo. Thêm video mới: chép một khối, đổi keys/chữ/cảnh.
import AppKit

let note = ["Họp dự án · Thứ Hai 14/12", "•  Chốt giao diện cửa sổ cấp quyền", "•  Thêm video hướng dẫn phím tắt",
            "•  Kiểm thử trên macOS 26", "Hạn chót: thứ Sáu, 18/12"]
let mainWin = CGRect(x: 360, y: 150, width: 1200, height: 580)

/// Thẻ "Chữ nhận diện được" giống cửa sổ thật
func resultCard(_ t: Double, _ t0: Double, _ title: String, _ lines: [String], info: String, done: String, click: Double,
                buttons: [String] = ["Dịch", "Chép tất cả"]) -> CGPoint {
    let r = CGRect(x: 1080, y: 330, width: 640, height: 430)
    let b2 = CGRect(x: r.maxX - 160, y: r.maxY - 54, width: 142, height: 36)
    pop(t, t0, r) {
        card(r, rad: 16); lights(r.minX + 18, r.minY + 14, 13)
        text(title, r.midX, r.minY + 10, 16, .semibold, rgb(0.85, 0.85, 0.88), align: 1)
        for (i, l) in lines.enumerated() {
            text(l, r.minX + 26, r.minY + 56 + CGFloat(i) * 40, 22, i == 0 ? .semibold : .regular,
                 alpha: easeOut(prog(t, t0 + 0.4 + Double(i) * 0.12, t0 + 0.65 + Double(i) * 0.12)))
        }
        let ok = t >= click + 0.1
        text(ok ? done : info, r.minX + 20, r.maxY - 46, 15, .regular, ok ? green : grey)
        if buttons.count > 1 { button(CGRect(x: b2.minX - 90, y: b2.minY, width: 80, height: 36), buttons[0]) }
        button(b2, buttons.last!, primary: true, pressed: t >= click && t < click + 0.15)
    }
    return CGPoint(x: b2.midX - 8, y: b2.midY - 4)
}

let demos: [Demo] = [
    // ⇧⌘R quét chữ
    Demo(id: "ocr", title: "Quét chữ trên màn hình", keys: "⇧⌘R", app: "Xem trước",
         steps: ["Kéo chọn vùng có chữ", "Chữ hiện ra · sửa, chép hoặc dịch"]) { t in
        _ = paper(mainWin, "ghi-chu-hop.png", note, size: 34)
        selectRegion(t, 3.4, from: CGPoint(x: 1000, y: 820), CGPoint(x: 390, y: 200), CGPoint(x: 1080, y: 460))
        let b = resultCard(t, 5.8, "Chữ nhận diện được", Array(note.prefix(4)),
                           info: "4 dòng · bôi đen rồi ⌘C để chép · esc để đóng", done: "Đã chép tất cả ✓", click: 7.5)
        cursor(t, [(6.7, CGPoint(x: 900, y: 820)), (7.4, b)], click: 7.5, show: (6.7, 9.0))
    },

    // ⇧⌘V lịch sử clipboard
    Demo(id: "history", title: "Lịch sử đã chép", keys: "⇧⌘V", app: "Ghi chú",
         steps: ["↑ ↓ chọn mục đã chép trước đó", "Enter · dán ngay vào chỗ đang gõ"], mid: 6.2) { t in
        let c = paper(mainWin, "Thư gửi khách", ["Chào anh Minh,", "Em gửi lại báo giá như đã hẹn.", ""], size: 32)
        let pasted = t >= 6.35
        let caretY = c.minY + 50 + 2 * 54
        if pasted { text("Cảm ơn anh đã phản hồi sớm!", c.minX + 50, caretY, 32, .regular, ink) }
        if Int(t * 2) % 2 == 0 {
            C.setFillColor(accent)
            C.fill(CGRect(x: c.minX + 52 + (pasted ? textW("Cảm ơn anh đã phản hồi sớm!", 32) : 0), y: caretY + 4, width: 3, height: 36))
        }
        let items: [(String, String)] = [("doc.text", "Báo giá tháng 12 – ClipStack"), ("link", "clipstack.app/huong-dan"),
                                         ("photo", "Ảnh chụp màn hình 09.41"), ("phone", "0912 345 678"),
                                         ("text.quote", "Cảm ơn anh đã phản hồi sớm!")]
        let r = CGRect(x: 1000, y: 180, width: 620, height: 470)
        let sel = t < 4.3 ? 0 : t < 4.8 ? 1 : t < 5.3 ? 2 : t < 5.8 ? 3 : 4
        pop(t, 3.4, r, out: 6.2) {
            card(r)
            fillRR(CGRect(x: r.minX + 20, y: r.minY + 20, width: r.width - 40, height: 52), 12, rgb(1, 1, 1, 0.08))
            sym("magnifyingglass", CGRect(x: r.minX + 36, y: r.minY + 34, width: 24, height: 24), grey)
            text("Tìm trong lịch sử…", r.minX + 72, r.minY + 32, 22, .regular, grey)
            for (i, it) in items.enumerated() {
                let y = r.minY + 92 + CGFloat(i) * 72
                if i == sel { fillRR(CGRect(x: r.minX + 14, y: y, width: r.width - 28, height: 64), 12, accentA(0.85)) }
                sym(it.0, CGRect(x: r.minX + 34, y: y + 18, width: 28, height: 28), white)
                text(it.1, r.minX + 80, y + 17, 24, .medium)
                text("⌘\(i + 1)", r.maxX - 36, y + 19, 20, .regular, rgb(1, 1, 1, 0.5), align: 2)
            }
        }
        for (i, at) in [4.3, 4.8, 5.3, 5.8].enumerated() { _ = i; keyChip("↓", 1700, 420, t, at) }
        keyChip("⏎ Enter", 1700, 420, t, 6.25)
        toast("Đã dán", t, 6.45, y: 780, until: 8.6)
    },

    // ⇧⌘T dịch chữ đang bôi đen
    Demo(id: "translate", title: "Dịch chữ đang bôi đen", keys: "⇧⌘T", app: "Safari", pre: "Bôi đen chữ rồi",
         steps: ["Bản dịch hiện ngay cạnh chữ", "Bấm Chép để lấy bản dịch"], mid: 6.4) { t in
        let c = window(mainWin, "Apple Newsroom", dark: false, body: rgb(0.99, 0.99, 0.98))
        let lines = ["Introducing a new way to work", "The update brings faster performance", "and a redesigned home screen.",
                     "Available this fall as a free update."]
        let sel = CGRect(x: c.minX + 46, y: c.minY + 138, width: 560, height: 100)
        C.setFillColor(hex(0xB3D7FF)); C.fill(sel)
        for (i, l) in lines.enumerated() { text(l, c.minX + 50, c.minY + 50 + CGFloat(i) * 52 + (i > 0 ? 34 : 0), i == 0 ? 40 : 30, i == 0 ? .bold : .regular, ink) }
        let r = CGRect(x: 980, y: 380, width: 660, height: 300)
        let b = CGRect(x: r.maxX - 150, y: r.maxY - 62, width: 128, height: 42)
        pop(t, 3.5, r) {
            card(r)
            text("Dịch · Anh → Việt", r.minX + 28, r.minY + 22, 20, .semibold, grey)
            text("Bản cập nhật mang lại hiệu năng nhanh hơn", r.minX + 28, r.minY + 70, 28, .semibold,
                 alpha: easeOut(prog(t, 3.9, 4.3)))
            text("và màn hình chính được thiết kế lại.", r.minX + 28, r.minY + 112, 28, .semibold,
                 alpha: easeOut(prog(t, 4.1, 4.5)))
            let ok = t >= 7.3
            text(ok ? "Đã chép bản dịch ✓" : "Tự nhận diện ngôn ngữ", r.minX + 28, r.maxY - 52, 18, .regular, ok ? green : grey)
            button(b, "Chép", primary: true, pressed: t >= 7.2 && t < 7.35)
        }
        cursor(t, [(6.4, CGPoint(x: 900, y: 820)), (7.1, CGPoint(x: b.midX - 8, y: b.midY - 4))], click: 7.2, show: (6.4, 8.8))
    },

    // ⌃⌥Q quét mã QR
    Demo(id: "qr", title: "Quét mã QR trên màn hình", keys: "⌃⌥Q", app: "Xem trước",
         steps: ["Kéo chọn quanh mã QR", "Mở liên kết hoặc chép nội dung"]) { t in
        let c = window(mainWin, "poster-su-kien.png", dark: false, body: hex(0x1E1B4B))
        text("Hội thảo Mac 2026", c.minX + 70, c.minY + 90, 64, .heavy)
        text("Thứ Bảy 19/12 · 9:00 · Hội trường A", c.minX + 74, c.minY + 180, 30, .medium, rgb(1, 1, 1, 0.75))
        text("Quét mã để đăng ký →", c.minX + 74, c.minY + 330, 32, .semibold, hex(0xFDE047))
        let q = CGRect(x: c.maxX - 400, y: c.minY + 90, width: 320, height: 320)
        fillRR(q.insetBy(dx: -24, dy: -24), 20, white)
        var seed: UInt64 = 42
        let n = 25, s = q.width / CGFloat(n)
        C.setFillColor(rgb(0.05, 0.05, 0.1))
        for y in 0..<n { for x in 0..<n {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            let finder = [(0, 0), (n - 7, 0), (0, n - 7)].contains { x >= $0.0 && x < $0.0 + 7 && y >= $0.1 && y < $0.1 + 7 }
            if finder { continue }
            if seed >> 60 & 1 == 1 { C.fill(CGRect(x: q.minX + CGFloat(x) * s, y: q.minY + CGFloat(y) * s, width: s, height: s)) }
        } }
        for (fx, fy) in [(0, 0), (n - 7, 0), (0, n - 7)] {
            let o = CGRect(x: q.minX + CGFloat(fx) * s, y: q.minY + CGFloat(fy) * s, width: 7 * s, height: 7 * s)
            C.fill(o); C.setFillColor(white); C.fill(o.insetBy(dx: s, dy: s))
            C.setFillColor(rgb(0.05, 0.05, 0.1)); C.fill(o.insetBy(dx: 2 * s, dy: 2 * s))
        }
        selectRegion(t, 3.4, from: CGPoint(x: 900, y: 820), CGPoint(x: q.minX - 40, y: q.minY - 40), CGPoint(x: q.maxX + 40, y: q.maxY + 40))
        let r = CGRect(x: 560, y: 380, width: 800, height: 250)
        let open = CGRect(x: r.maxX - 290, y: r.maxY - 76, width: 130, height: 48)
        pop(t, 5.8, r) {
            card(r)
            sym("qrcode.viewfinder", CGRect(x: r.minX + 30, y: r.minY + 30, width: 54, height: 54), accent)
            text("Đã đọc mã QR", r.minX + 104, r.minY + 30, 22, .semibold, grey)
            text("https://hoithaomac.vn/dang-ky", r.minX + 104, r.minY + 66, 32, .semibold)
            button(open, "Mở", primary: true, pressed: t >= 7.4 && t < 7.55)
            button(CGRect(x: r.maxX - 150, y: open.minY, width: 120, height: 48), "Chép")
        }
        cursor(t, [(6.6, CGPoint(x: 900, y: 860)), (7.3, CGPoint(x: open.midX - 8, y: open.midY - 4))], click: 7.4, show: (6.6, 8.8))
    },

    // ⌃⌥C lấy màu
    Demo(id: "color", title: "Lấy màu trên màn hình", keys: "⌃⌥C", app: "Xem trước",
         steps: ["Di kính lúp tới màu cần lấy", "Bấm chuột · mã màu đã được chép"], mid: 6.3) { t in
        let c = window(mainWin, "bang-mau.png", dark: true)
        let cols = [0xF97316, 0xFACC15, 0x22C55E, 0x0EA5E9, 0x7B5CFA, 0xEC4899]
        let sw = (c.width - 120) / CGFloat(cols.count)
        for (i, v) in cols.enumerated() {
            fillRR(CGRect(x: c.minX + 60 + CGFloat(i) * sw, y: c.minY + 60, width: sw - 20, height: c.height - 120), 18, hex(v))
        }
        let pick = CGPoint(x: c.minX + 60 + 4.5 * sw - 10, y: c.minY + 250)
        let p = path(t, [(3.4, CGPoint(x: 700, y: 820)), (4.3, CGPoint(x: c.minX + 60 + 1.5 * sw, y: c.minY + 300)),
                         (5.0, CGPoint(x: c.minX + 60 + 3.5 * sw, y: c.minY + 220)), (5.8, pick)])
        if t >= 3.4, t < 6.4 {
            faded(easeOut(prog(t, 3.4, 3.6))) {
                // màu dưới kính = ô gần nhất
                let idx = max(0, min(cols.count - 1, Int((p.x - c.minX - 60) / sw)))
                let inside = p.y > c.minY + 60 && p.y < c.maxY - 60 && p.x > c.minX + 60
                let col = inside ? hex(cols[idx]) : rgb(0.17, 0.17, 0.19)
                let lr: CGFloat = 110, center = CGPoint(x: p.x, y: p.y)
                C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: rgb(0, 0, 0, 0.5))
                circle(center, lr, col); C.restoreGState()
                C.saveGState(); C.addEllipse(in: CGRect(x: p.x - lr, y: p.y - lr, width: 2 * lr, height: 2 * lr)); C.clip()
                C.setStrokeColor(rgb(0, 0, 0, 0.12)); C.setLineWidth(1)
                for k in stride(from: -lr, through: lr, by: 22) {
                    C.move(to: CGPoint(x: p.x + k, y: p.y - lr)); C.addLine(to: CGPoint(x: p.x + k, y: p.y + lr))
                    C.move(to: CGPoint(x: p.x - lr, y: p.y + k)); C.addLine(to: CGPoint(x: p.x + lr, y: p.y + k))
                }
                C.strokePath(); C.restoreGState()
                C.setStrokeColor(white); C.setLineWidth(5); C.strokeEllipse(in: CGRect(x: p.x - lr, y: p.y - lr, width: 2 * lr, height: 2 * lr))
                C.setStrokeColor(white); C.setLineWidth(3); C.stroke(CGRect(x: p.x - 11, y: p.y - 11, width: 22, height: 22))
                if t >= 6.0 { ripple(p, prog(t, 6.0, 6.4)) }
            }
        }
        let r = CGRect(x: 1180, y: 560, width: 500, height: 170)
        pop(t, 6.3, r) {
            card(r)
            fillRR(CGRect(x: r.minX + 26, y: r.minY + 26, width: 118, height: 118), 18, hex(0x7B5CFA))
            text("#7B5CFA", r.minX + 170, r.minY + 30, 44, .bold, white, mono: true)
            text("rgb(123, 92, 250)", r.minX + 172, r.minY + 88, 22, .regular, grey, mono: true)
            text("✓ Đã chép", r.maxX - 28, r.minY + 116, 20, .semibold, green, align: 2)
        }
    },

    // ⌥⌘N ghi chú
    Demo(id: "notes", title: "Ghi chú nhanh", keys: "⌥⌘N", app: "Safari",
         steps: ["Bảng ghi chú hiện ra · gõ luôn", "Tự lưu · nhấn lại ⌥⌘N để ẩn"], mid: 7.0) { t in
        _ = window(mainWin, "Trang web đang đọc", dark: false, body: rgb(0.99, 0.99, 0.98))
        let r = CGRect(x: 1180, y: 160, width: 560, height: 560)
        let slide = easeOut(prog(t, 3.4, 3.9)) * (1 - ease(prog(t, 8.2, 8.6)))
        guard slide > 0 else { return }
        faded(slide) {
            C.translateBy(x: CGFloat(1 - slide) * 300, y: 0)
            card(r)
            sym("note.text", CGRect(x: r.minX + 28, y: r.minY + 26, width: 30, height: 30), hex(0xFACC15))
            text("Ghi chú", r.minX + 70, r.minY + 26, 26, .bold)
            let full = "Gọi lại cho anh Minh lúc 15h\nGửi báo giá bản cuối\nMua mực máy in"
            let n = Int(Double(full.count) * prog(t, 4.0, 6.6))
            let shown = String(full.prefix(n))
            for (i, l) in shown.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                text("• " + l, r.minX + 30, r.minY + 90 + CGFloat(i) * 50, 26, .regular)
            }
            let ok = t >= 7.0
            text(ok ? "✓ Đã lưu" : "Đang gõ…", r.minX + 30, r.maxY - 50, 18, .regular, ok ? green : grey)
        }
        keyChip("⌥⌘N", 1460, 760, t, 8.0)
    },

    // ⇧⌘E tháo ổ ngoài
    Demo(id: "eject", title: "Tháo ổ cắm ngoài an toàn", keys: "⇧⌘E", app: "Finder",
         steps: ["Có nhiều ổ thì chọn ổ cần tháo", "Đợi ghi xong rồi tự Eject · rút ra được"], mid: 6.0) { t in
        let c = window(mainWin, "SSD 240", dark: true)
        C.setFillColor(rgb(1, 1, 1, 0.04)); C.fill(CGRect(x: c.minX, y: c.minY, width: 260, height: c.height))
        text("Vị trí", c.minX + 24, c.minY + 24, 16, .semibold, grey)
        let gone = t >= 7.4
        let side = gone ? ["Macintosh HD", "USB 32GB"] : ["Macintosh HD", "SSD 240", "USB 32GB"]
        for (i, s) in side.enumerated() {
            sym(s == "Macintosh HD" ? "internaldrive" : "externaldrive", CGRect(x: c.minX + 24, y: c.minY + 60 + CGFloat(i) * 46, width: 26, height: 26), grey)
            text(s, c.minX + 62, c.minY + 60 + CGFloat(i) * 46, 20, .regular)
        }
        for (i, f) in ["Codex", "snow.zip", "sprites", "video-du-lich.mov"].enumerated() {
            let x = c.minX + 320 + CGFloat(i % 4) * 210
            sym(f.contains(".") ? "doc.fill" : "folder.fill", CGRect(x: x + 40, y: c.minY + 60, width: 100, height: 90), f.contains(".") ? rgb(0.85, 0.85, 0.9) : hex(0x5AC8FA))
            text(f, x + 90, c.minY + 170, 18, .regular, white, align: 1)
        }
        let r = CGRect(x: 1040, y: 360, width: 560, height: 260)
        let drives = [("SSD 240", "Còn trống 98 GB"), ("USB 32GB", "Còn trống 12 GB")]
        var btn = CGPoint.zero
        pop(t, 3.4, r, out: 6.9) {
            card(r)
            sym("eject.fill", CGRect(x: r.minX + 26, y: r.minY + 24, width: 26, height: 26), orange)
            text("Eject ổ nào?", r.minX + 64, r.minY + 22, 24, .bold)
            for (i, d) in drives.enumerated() {
                let y = r.minY + 80 + CGFloat(i) * 84
                fillRR(CGRect(x: r.minX + 18, y: y, width: r.width - 36, height: 72), 14, rgb(1, 1, 1, 0.06))
                sym("externaldrive.fill", CGRect(x: r.minX + 36, y: y + 20, width: 34, height: 32), white)
                text(d.0, r.minX + 86, y + 10, 22, .semibold)
                text(d.1, r.minX + 86, y + 40, 16, .regular, grey)
                let b = CGRect(x: r.maxX - 150, y: y + 16, width: 116, height: 40)
                if i == 0 {
                    btn = CGPoint(x: b.midX - 8, y: b.midY - 4)
                    if t >= 5.2 {
                        text("Đang chờ ghi xong…", b.maxX, y + 24, 16, .medium, orange, align: 2)
                        bar(CGRect(x: r.minX + 86, y: y + 64, width: r.width - 140, height: 4), prog(t, 5.2, 6.8), orange)
                    } else { button(b, "Eject", symbol: "eject.fill", color: orange.copy(alpha: t >= 5.1 ? 0.6 : 1)!) }
                } else { button(b, "Eject", symbol: "eject.fill", color: orange) }
            }
        }
        if btn == .zero { btn = CGPoint(x: r.maxX - 100, y: r.minY + 112) }
        cursor(t, [(4.2, CGPoint(x: 900, y: 860)), (5.0, btn)], click: 5.1, show: (4.2, 6.0))
        toast("Đã tháo SSD 240 · có thể rút ra", t, 7.0, symbol: "checkmark.circle.fill", y: 780)
    },

    // ⇧⌘H bảng theo dõi
    Demo(id: "monitor", title: "Theo dõi CPU / RAM", keys: "⇧⌘H", app: "Xcode",
         steps: ["Bảng nhỏ nổi ở góc · xem app nào đang ngốn máy", "Nhấn lại ⇧⌘H để ẩn"], mid: 7.6) { t in
        _ = window(mainWin, "ClipStack — Xcode", dark: true)
        let r = CGRect(x: 1400, y: 70, width: 470, height: 400)
        let a = easeOut(prog(t, 3.4, 3.8)) * (1 - ease(prog(t, 8.3, 8.6)))
        faded(a) {
            C.translateBy(x: CGFloat(1 - a) * 120, y: 0)
            card(r)
            let wob = { (k: Double) in 0.5 + 0.5 * sin(t * 2.2 + k) }
            let rows: [(String, Double, CGColor)] = [("CPU", 0.30 + 0.25 * wob(0), accent), ("RAM", 0.62 + 0.04 * wob(1), hex(0x0EA5E9)),
                                                     ("Ổ đĩa", 0.41, green)]
            for (i, row) in rows.enumerated() {
                let y = r.minY + 30 + CGFloat(i) * 62
                text(row.0, r.minX + 26, y, 20, .semibold)
                text("\(Int(row.1 * 100))%", r.maxX - 26, y, 20, .semibold, white, align: 2, mono: true)
                bar(CGRect(x: r.minX + 26, y: y + 32, width: r.width - 52, height: 10), row.1, row.2)
            }
            text("Đang dùng nhiều", r.minX + 26, r.minY + 222, 16, .semibold, grey)
            for (i, app) in [("Xcode", 18 + 10 * wob(2)), ("Safari", 9 + 4 * wob(3)), ("ClipStack", 0.4)].enumerated() {
                let y = r.minY + 256 + CGFloat(i) * 42
                text(app.0, r.minX + 26, y, 20, .regular)
                text(String(format: "%.1f%%", app.1), r.maxX - 26, y, 20, .regular, grey, align: 2, mono: true)
            }
        }
        keyChip("⇧⌘H", 1635, 500, t, 8.15)
    },

    // ⇧⌘M chuyển sang ổ ngoài
    Demo(id: "move", title: "Chuyển file sang ổ ngoài", keys: "⇧⌘M", app: "Finder", pre: "Chọn file trong Finder rồi",
         steps: ["Chép sang ổ ngoài · kiểm tra xong mới xoá bản gốc", "Xong · bấm Eject nếu muốn rút ổ"], mid: 6.4) { t in
        let c = window(mainWin, "Tải về", dark: true)
        let files = [("doc.richtext", "bao-gia-thang-12.pdf", "1,2 MB"), ("film", "video-du-lich.mov", "3,4 GB"),
                     ("photo", "anh-chup-man-hinh.png", "820 KB"), ("doc.zipper", "snow.zip", "96 MB")]
        let moved = t >= 6.2
        var row = 0
        for f in files {
            if moved && f.1 == "video-du-lich.mov" { continue }
            let y = c.minY + 30 + CGFloat(row) * 56
            if f.1 == "video-du-lich.mov" { fillRR(CGRect(x: c.minX + 16, y: y - 6, width: c.width - 32, height: 50), 8, orange) }
            sym(f.0, CGRect(x: c.minX + 36, y: y + 4, width: 30, height: 30), white)
            text(f.1, c.minX + 86, y + 6, 22, .regular)
            text(f.2, c.maxX - 40, y + 6, 20, .regular, rgb(1, 1, 1, 0.6), align: 2)
            row += 1
        }
        let r = CGRect(x: 1180, y: 560, width: 560, height: 150)
        pop(t, 3.4, r) {
            card(r)
            let done = t >= 6.4
            sym(done ? "checkmark.circle.fill" : "arrow.right.circle.fill", CGRect(x: r.minX + 24, y: r.minY + 24, width: 36, height: 36), done ? green : accent)
            text(done ? "Đã chuyển sang SSD 240" : "Đang chuyển sang SSD 240", r.minX + 74, r.minY + 26, 22, .semibold)
            if done {
                text("video-du-lich.mov · 3,4 GB", r.minX + 74, r.minY + 62, 18, .regular, grey)
                button(CGRect(x: r.maxX - 150, y: r.maxY - 62, width: 126, height: 42), "Eject", symbol: "eject.fill", color: accent)
            } else {
                let f = ease(prog(t, 3.6, 6.1))
                text(String(format: "video-du-lich.mov · %.1f / 3,4 GB · 142 MB/s", 3.4 * f), r.minX + 74, r.minY + 62, 18, .regular, grey)
                bar(CGRect(x: r.minX + 24, y: r.maxY - 40, width: r.width - 48, height: 10), f)
            }
        }
    },

    // ⌃⌥H hẹn giờ
    Demo(id: "timer", title: "Hẹn giờ / bấm giờ", keys: "⌃⌥H", app: "Finder",
         steps: ["Chọn thời gian · đồng hồ chạy ở góc", "Hết giờ sẽ reo · ⌃⌥H để tắt chuông"], mid: 6.6) { t in
        let r = CGRect(x: 660, y: 200, width: 600, height: 460)
        let pick = CGRect(x: r.minX + 30 + 140, y: r.maxY - 100, width: 120, height: 64)
        let started = t >= 5.0
        let remain = started ? max(0, 300 - (t - 5.0) * 90) : 300   // tua nhanh cho dễ thấy
        let ringing = remain <= 0
        pop(t, 3.4, r) {
            card(r)
            text("Hẹn giờ", r.minX + 30, r.minY + 26, 24, .bold)
            let center = CGPoint(x: r.midX, y: r.minY + 200)
            C.setLineWidth(16); C.setStrokeColor(rgb(1, 1, 1, 0.1))
            C.strokeEllipse(in: CGRect(x: center.x - 110, y: center.y - 110, width: 220, height: 220))
            if started {
                C.setStrokeColor(ringing ? orange : accent); C.setLineCap(.round)
                C.addArc(center: center, radius: 110, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * CGFloat(remain / 300), clockwise: false)
                C.strokePath()
            }
            let shake: CGFloat = ringing ? CGFloat(sin(t * 60)) * 6 : 0
            text(ringing ? "Hết giờ!" : String(format: "%02d:%02d", Int(remain) / 60, Int(remain) % 60),
                 center.x + shake, center.y - 32, 54, .bold, ringing ? orange : white, align: 1, mono: !ringing)
            for (i, m) in ["1 phút", "5 phút", "10 phút", "25 phút"].enumerated() {
                let b = CGRect(x: r.minX + 30 + CGFloat(i) * 140, y: r.maxY - 100, width: 120, height: 64)
                button(b, m, primary: i == 1 && started, pressed: i == 1 && t >= 4.9 && t < 5.05)
            }
        }
        cursor(t, [(4.0, CGPoint(x: 1200, y: 860)), (4.8, CGPoint(x: pick.midX - 8, y: pick.midY - 4))], click: 4.9, show: (4.0, 5.8))
        if ringing { sym("bell.fill", CGRect(x: r.maxX - 70, y: r.minY + 22, width: 36, height: 36), orange) }
        keyChip("⌃⌥H", 960, 700, t, 8.4)
        if t >= 8.5 { toast("Đã tắt chuông", t, 8.5, symbol: "bell.slash.fill", col: grey, y: 780) }
    },

    // ⌘Q chống thoát nhầm
    Demo(id: "quit", title: "Chặn ⌘Q bấm nhầm", keys: "⌘Q", app: "Ghi chú", pre: "Lỡ tay",
         steps: ["App không tắt ngay · hiện lời nhắc", "Nhấn ⌘Q lần nữa mới thoát thật"], mid: 6.0) { t in
        let a = 1 - ease(prog(t, 7.0, 7.5))
        faded(a) { _ = paper(mainWin, "Ghi chú", ["Việc cần làm hôm nay", "•  Viết README cho ClipStack", "•  Gửi bản DMG cho nhóm", "•  Quay video hướng dẫn"]) }
        toast("Nhấn ⌘Q lần nữa để thoát", t, 3.5, symbol: "hand.raised.fill", col: orange, y: 780, until: 6.6)
        keyChip("⌘Q", 960, 640, t, 6.6)
        toast("Đã thoát Ghi chú", t, 7.4, symbol: "checkmark.circle.fill", y: 480)
    },
]
