// Video gộp nhiều tính năng + video cho phần không có phím tắt. Cùng id với Scenes.swift thì thay bản cũ.
import AppKit

/// Con trỏ đi theo các mốc, bấm nhiều lần
func pointer(_ t: Double, _ pts: [(Double, CGPoint)], clicks: [Double] = [], show: (Double, Double)) {
    guard t >= show.0, t < show.1 + 0.25 else { return }
    let p = path(t, pts)
    for c in clicks where t >= c { ripple(p, prog(t, c, c + 0.45)) }
    let pressed = clicks.contains { t >= $0 && t < $0 + 0.15 }
    arrow(p, pressed: pressed, alpha: easeOut(prog(t, show.0, show.0 + 0.2)) * (1 - prog(t, show.1, show.1 + 0.25)))
}
/// Tâm của mục thứ i trong contextMenu đặt ở (x, y)
func menuPt(_ items: [String], _ i: Int, _ x: CGFloat, _ y: CGFloat, width: CGFloat = 380) -> CGPoint {
    var yy = y + 8
    for k in 0..<i { yy += items[k] == "-" ? 14 : 40 }
    return CGPoint(x: x + width * 0.45, y: yy + 14)
}
/// Thẻ tiến trình góc trên phải: chạy t0→t1, rồi báo xong tới t1+0.9
func progressCard(_ t: Double, _ t0: Double, _ t1: Double, _ title: String, _ detail: String, done: String,
                  at r: CGRect = CGRect(x: 1340, y: 60, width: 540, height: 132)) {
    pop(t, t0, r, out: t1 + 0.9) {
        card(r)
        let ok = t >= t1
        sym(ok ? "checkmark.circle.fill" : "arrow.triangle.2.circlepath.circle.fill",
            CGRect(x: r.minX + 22, y: r.minY + 22, width: 34, height: 34), ok ? green : accent)
        text(ok ? done : title, r.minX + 70, r.minY + 24, 22, .semibold)
        text(detail, r.minX + 70, r.minY + 58, 17, .regular, grey)
        if !ok { bar(CGRect(x: r.minX + 22, y: r.maxY - 34, width: r.width - 44, height: 10), ease(prog(t, t0 + 0.1, t1))) }
    }
}
func heldKey(_ s: String, _ x: CGFloat, _ y: CGFloat, _ t: Double, _ a: Double, _ b: Double) {
    let al = prog(t, a, a + 0.1) * (1 - prog(t, b, b + 0.15))
    guard al > 0 else { return }
    faded(al) {
        let w = max(70, textW(s, 30, .semibold) + 40), r = CGRect(x: x - w / 2, y: y, width: w, height: 62)
        C.saveGState(); C.setShadow(offset: .zero, blur: 30, color: accentA(0.8)); fillRR(r, 14, rgb(0.86, 0.82, 1)); C.restoreGState()
        text(s, r.midX, r.minY + 12, 30, .semibold, accent, align: 1)
        text("đang giữ", r.midX, r.maxY + 6, 16, .medium, rgb(1, 1, 1, 0.7), align: 1)
    }
}
/// Cửa sổ nhỏ minh hoạ (ảnh xem trước)
func miniWindow(_ r: CGRect, _ title: String, _ col: CGColor, lines: Int = 4) {
    fillRR(r, 10, rgb(0.96, 0.96, 0.97))
    C.saveGState(); rr(r, 10); C.clip()
    C.setFillColor(col); C.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: r.height * 0.18))
    for i in 0..<lines {
        C.setFillColor(rgb(0.75, 0.75, 0.8))
        C.fill(CGRect(x: r.minX + r.width * 0.08, y: r.minY + r.height * (0.3 + 0.14 * CGFloat(i)), width: r.width * (i % 2 == 0 ? 0.8 : 0.6), height: r.height * 0.05))
    }
    C.restoreGState()
    text(title, r.midX, r.maxY + 8, 17, .medium, white, align: 1)
}

let histItems: [(String, String)] = [("doc.text", "Báo giá tháng 12 – ClipStack"), ("link", "clipstack.app/huong-dan"),
                                     ("photo", "Ảnh chụp màn hình 09.41"), ("phone", "0912 345 678"),
                                     ("text.quote", "Cảm ơn anh đã phản hồi sớm!")]
func historyPanel(_ r: CGRect, sel: Int, pinned: Set<Int> = [], removed: Set<Int> = [], buttons: Bool = false) {
    card(r)
    fillRR(CGRect(x: r.minX + 20, y: r.minY + 20, width: r.width - 40, height: 52), 12, rgb(1, 1, 1, 0.08))
    sym("magnifyingglass", CGRect(x: r.minX + 36, y: r.minY + 34, width: 24, height: 24), grey)
    text("Tìm trong lịch sử…", r.minX + 72, r.minY + 32, 22, .regular, grey)
    var row = 0
    for (i, it) in histItems.enumerated() where !removed.contains(i) {
        let y = r.minY + 92 + CGFloat(row) * 72
        if i == sel { fillRR(CGRect(x: r.minX + 14, y: y, width: r.width - 28, height: 64), 12, accentA(0.85)) }
        if it.0 == "photo" {
            fillRR(CGRect(x: r.minX + 28, y: y + 12, width: 52, height: 40), 6, hex(0x5AC8FA))
            text(it.1, r.minX + 96, y + 17, 24, .medium)
        } else {
            sym(it.0, CGRect(x: r.minX + 34, y: y + 18, width: 28, height: 28), white)
            text(it.1, r.minX + 80, y + 17, 24, .medium)
        }
        if pinned.contains(i) { sym("pin.fill", CGRect(x: r.maxX - 110, y: y + 20, width: 24, height: 24), orange) }
        if buttons && i == sel {
            for (k, s) in ["qrcode", "square.and.arrow.up"].enumerated() {
                let b = CGRect(x: r.maxX - 140 + CGFloat(k) * 56, y: y + 10, width: 44, height: 44)
                fillRR(b, 10, rgb(1, 1, 1, 0.2)); sym(s, b.insetBy(dx: 10, dy: 10), white)
            }
        } else {
            text("⌘\(row + 1)", r.maxX - 36, y + 19, 20, .regular, rgb(1, 1, 1, 0.5), align: 2)
        }
        row += 1
    }
}

let demos2: [Demo] = [
    // ⇧⌘V: dán + chia sẻ / QR + ghim, xoá
    Demo(id: "history", title: "Lịch sử đã chép", keys: "⇧⌘V", app: "Ghi chú",
         steps: ["↑ ↓ chọn · Enter dán vào chỗ đang gõ", "Dòng ảnh: chia sẻ link kèm mã QR", "⌘P ghim mục hay dùng · ⌘⌫ xoá"],
         times: [0.4, 3.4, 7.5, 11.2], dur: 15) { t in
        let c = paper(mainWin, "Thư gửi khách", ["Chào anh Minh,", "Em gửi lại báo giá như đã hẹn.", ""], size: 32)
        let pasted = t >= 6.35, caretY = c.minY + 50 + 2 * 54
        if pasted { text("Cảm ơn anh đã phản hồi sớm!", c.minX + 50, caretY, 32, .regular, ink) }
        if t < 7.5, Int(t * 2) % 2 == 0 {
            C.setFillColor(accent)
            C.fill(CGRect(x: c.minX + 52 + (pasted ? textW("Cảm ơn anh đã phản hồi sớm!", 32) : 0), y: caretY + 4, width: 3, height: 36))
        }
        let r = CGRect(x: 1000, y: 180, width: 620, height: 470)
        pop(t, 3.4, r, out: 6.2) { historyPanel(r, sel: t < 4.3 ? 0 : t < 4.8 ? 1 : t < 5.3 ? 2 : t < 5.8 ? 3 : 4) }
        for at in [4.3, 4.8, 5.3, 5.8] { keyChip("↓", 1700, 420, t, at) }
        keyChip("⏎ Enter", 1700, 420, t, 6.25)
        toast("Đã dán", t, 6.45, y: 780, until: 7.3)
        // mở lại: dòng ảnh → chia sẻ
        keyChip("⇧⌘V", 1310, 120, t, 7.55)
        let sel = t < 11.5 ? 2 : t < 11.9 ? 3 : t < 13.0 ? 4 : 3
        pop(t, 7.7, r) {
            historyPanel(r, sel: sel, pinned: t >= 12.45 ? [4] : [], removed: t >= 13.55 ? [3] : [], buttons: t < 11.2)
        }
        let share = CGPoint(x: r.maxX - 62, y: r.minY + 92 + 2 * 72 + 32)
        pointer(t, [(8.2, CGPoint(x: 900, y: 860)), (8.9, share)], clicks: [9.0], show: (8.2, 9.6))
        let q = CGRect(x: 410, y: 210, width: 540, height: 470)
        pop(t, 9.3, q, out: 11.0) {
            card(q)
            qrCode(CGRect(x: q.midX - 120, y: q.minY + 50, width: 240, height: 240), seed: 7, pad: 18)
            text("✓ Đã chép link", q.midX, q.minY + 320, 26, .semibold, green, align: 1)
            text("tmpfiles.org/dl/8241/anh-chup.png", q.midX, q.minY + 362, 20, .regular, white, align: 1, mono: true)
            text("Tự xoá sau 24 giờ · quét để tải trên điện thoại", q.midX, q.minY + 404, 18, .regular, grey, align: 1)
        }
        for (s, at) in [("↓", 11.5), ("↓", 11.9), ("⌘P", 12.4), ("↑", 13.0), ("⌘⌫", 13.5)] { keyChip(s, 1700, 420, t, at) }
    },

    // ⇧⌘H: các tab + thu nhỏ
    Demo(id: "monitor", title: "Bảng tiện ích", keys: "⇧⌘H", app: "Xcode",
         steps: ["Hệ thống: CPU, RAM, app đang ngốn máy · tắt app treo", "Lịch tháng có âm lịch", "Pin: sức khoẻ, app tốn pin, báo 20% / 80%",
                 "Nút − thu nhỏ thành vòng tròn, bấm để mở lại"],
         times: [0.4, 3.4, 6.2, 8.5, 10.4], dur: 13.5) { t in
        _ = window(CGRect(x: 120, y: 150, width: 1100, height: 580), "ClipStack — Xcode", dark: true)
        let r = CGRect(x: 1290, y: 70, width: 580, height: 640)
        let tab = t < 6.3 ? 0 : t < 8.6 ? 2 : 3
        let mini = t >= 10.7 && t < 12.0
        let tabs = ["Hệ thống", "Hẹn giờ", "Lịch", "Pin"], tw = (r.width - 40) / 4
        let tabPt = { (i: Int) in CGPoint(x: r.minX + 20 + tw * (CGFloat(i) + 0.5), y: r.minY + 84) }
        let minus = CGPoint(x: r.maxX - 40, y: r.minY + 32)
        let bubble = CGPoint(x: r.maxX - 60, y: r.minY + 60)
        let a = easeOut(prog(t, 3.4, 3.8))
        if mini {
            let s = spring(prog(t, 10.7, 11.2))
            C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 10), blur: 30, color: rgb(0, 0, 0, 0.5))
            circle(bubble, 50 * s, rgb(0.2, 0.2, 0.23)); C.restoreGState()
            C.setStrokeColor(accent); C.setLineWidth(8); C.setLineCap(.round)
            C.addArc(center: bubble, radius: 40 * s, startAngle: -.pi / 2, endAngle: -.pi / 2 + 2 * .pi * 0.34, clockwise: false); C.strokePath()
            text("34%", bubble.x, bubble.y - 13, 22, .bold, white, align: 1)
        } else {
            faded(a) {
                C.translateBy(x: CGFloat(1 - a) * 120, y: 0)
                if t >= 12.0 { let s = spring(prog(t, 12.0, 12.5)); C.translateBy(x: r.maxX, y: r.minY); C.scaleBy(x: 0.6 + 0.4 * s, y: 0.6 + 0.4 * s); C.translateBy(x: -r.maxX, y: -r.minY) }
                card(r)
                text("ClipStack", r.minX + 24, r.minY + 18, 18, .semibold, grey)
                circle(minus, 16, rgb(1, 1, 1, 0.12)); text("−", minus.x, minus.y - 16, 26, .bold, white, align: 1)
                for (i, s) in tabs.enumerated() {
                    let b = CGRect(x: r.minX + 20 + tw * CGFloat(i), y: r.minY + 62, width: tw - 6, height: 44)
                    fillRR(b, 10, i == tab ? accent : rgb(1, 1, 1, 0.07))
                    text(s, b.midX, b.minY + 10, 19, .semibold, white, align: 1)
                }
                let y0 = r.minY + 130, x0 = r.minX + 26, w = r.width - 52
                switch tab {
                case 0:
                    let wob = 0.5 + 0.5 * sin(t * 2.4)
                    for (i, row) in [("CPU", 0.3 + 0.2 * wob, accent), ("RAM", 0.64, hex(0x0EA5E9)), ("Ổ đĩa", 0.41, green)].enumerated() {
                        let y = y0 + CGFloat(i) * 58
                        text(row.0, x0, y, 20, .semibold); text("\(Int(row.1 * 100))%", x0 + w, y, 20, .semibold, white, align: 2, mono: true)
                        bar(CGRect(x: x0, y: y + 32, width: w, height: 10), row.1, row.2)
                    }
                    for (i, s) in ["Tốn CPU", "Tốn RAM", "Cổng mở"].enumerated() {
                        let b = CGRect(x: x0 + CGFloat(i) * (w / 3), y: y0 + 190, width: w / 3 - 6, height: 36)
                        fillRR(b, 8, i == 0 ? rgb(1, 1, 1, 0.22) : rgb(1, 1, 1, 0.06)); text(s, b.midX, b.minY + 7, 17, .medium, white, align: 1)
                    }
                    for (i, p) in [("Xcode", "24%"), ("Safari", "11%"), ("Google Chrome", "8%"), ("ClipStack", "0,4%")].enumerated() {
                        let y = y0 + 250 + CGFloat(i) * 52
                        text(p.0, x0, y, 20, .regular); text(p.1, x0 + w - 44, y, 20, .regular, grey, align: 2, mono: true)
                        sym("xmark.circle.fill", CGRect(x: x0 + w - 26, y: y + 2, width: 24, height: 24), rgb(1, 1, 1, 0.4))
                    }
                case 2:
                    text("Tháng 12, 2026", x0, y0, 24, .bold)
                    text("Năm Bính Ngọ", x0 + w, y0 + 4, 18, .regular, grey, align: 2)
                    let cw = w / 7
                    for (i, d) in ["T2", "T3", "T4", "T5", "T6", "T7", "CN"].enumerated() {
                        text(d, x0 + cw * (CGFloat(i) + 0.5), y0 + 46, 16, .semibold, grey, align: 1)
                    }
                    for day in 1...31 {
                        let idx = day + 0, col = idx % 7, row = idx / 7
                        let cx = x0 + cw * (CGFloat(col) + 0.5), cy = y0 + 80 + CGFloat(row) * 66
                        if day == 11 { circle(CGPoint(x: cx, y: cy + 22), 30, accent) }
                        text("\(day)", cx, cy + 4, 22, .semibold, col >= 5 ? hex(0xFF8A80) : white, align: 1)
                        let l = (day + 11) % 30 + 1
                        text(l == 1 ? "1/11" : "\(l)", cx, cy + 34, 13, .regular, l == 1 ? orange : grey, align: 1)
                    }
                default:
                    sym("battery.75percent", CGRect(x: x0, y: y0, width: 90, height: 60), green)
                    text("82%", x0 + 110, y0 - 2, 52, .bold)
                    text("Đang dùng pin · còn khoảng 6 giờ", x0, y0 + 80, 19, .regular, grey)
                    text("Sức khoẻ pin: 91% · 214 lần sạc", x0, y0 + 112, 19, .regular, grey)
                    text("TỐN NĂNG LƯỢNG NHẤT", x0, y0 + 170, 16, .semibold, grey)
                    for (i, p) in ["Google Chrome", "Xcode", "Zoom"].enumerated() {
                        let y = y0 + 204 + CGFloat(i) * 46
                        text(p, x0, y, 20, .regular)
                        sym("xmark.circle.fill", CGRect(x: x0 + w - 26, y: y + 2, width: 24, height: 24), rgb(1, 1, 1, 0.4))
                    }
                    for (i, s) in ["Báo khi pin còn 20%", "Báo khi sạc tới 80% (để rút sạc)"].enumerated() {
                        let y = y0 + 360 + CGFloat(i) * 46
                        text(s, x0, y, 19, .regular)
                        fillRR(CGRect(x: x0 + w - 56, y: y, width: 56, height: 30), 15, green); circle(CGPoint(x: x0 + w - 15, y: y + 15), 12, white)
                    }
                }
            }
        }
        pointer(t, [(5.4, CGPoint(x: 1000, y: 800)), (6.2, tabPt(2)), (8.5, tabPt(3)), (10.5, minus), (11.8, bubble)],
                clicks: [6.3, 8.6, 10.6, 11.9], show: (5.4, 12.5))
    },

    // Chuột phải Finder
    Demo(id: "finder-menu", title: "Menu chuột phải trong Finder", keys: "", app: "Finder", pre: "Chuột phải chỗ trống → Tạo file mới",
         steps: ["Chuột phải file: chuyển sang PDF / Word", "Chọn nhiều file: Nén thành .zip", "Chia sẻ link: chép link + mã QR, tự xoá sau 24 giờ"],
         times: [0.4, 3.8, 7.6, 10.8], dur: 14.5) { t in
        let c = window(mainWin, "Dự án", dark: true)
        var files = ["Thiết kế", "bao-cao.docx", "anh-bia.png", "logo.png", "ghi-chu.txt"]
        if t >= 3.4 { files.append("Không tiêu đề.md") }
        if t >= 7.2 { files.append("bao-cao.pdf") }
        if t >= 10.2 { files.append("Lưu trữ.zip") }
        func pos(_ i: Int) -> CGPoint { CGPoint(x: c.minX + 50 + CGFloat(i % 6) * 185, y: c.minY + 40 + CGFloat(i / 6) * 175) }
        func ctr(_ name: String) -> CGPoint { let p = pos(files.firstIndex(of: name) ?? 0); return CGPoint(x: p.x + 60, y: p.y + 50) }
        for (i, f) in files.enumerated() {
            let p = pos(i)
            let sel = (f == "Không tiêu đề.md" && t < 3.9) || (f == "bao-cao.docx" && t >= 4.6 && t < 5.8)
                || ((f == "anh-bia.png" || f == "logo.png") && t >= 7.9 && t < 9.2) || (f == "anh-bia.png" && t >= 11.0 && t < 12.4)
            let born = f == "Không tiêu đề.md" ? 3.4 : f == "bao-cao.pdf" ? 7.2 : f == "Lưu trữ.zip" ? 10.2 : 0
            fileIcon(f, p.x, p.y, selected: sel, alpha: easeOut(prog(t, born, born + 0.3)))
        }
        // 1: chỗ trống → Tạo file mới → Markdown
        let m1 = ["Thư mục mới", "Lấy thông tin", "-", "Tạo file mới ▸", "Mở Terminal tại đây", "Sao chép đường dẫn thư mục này"]
        let p1 = CGPoint(x: c.minX + 640, y: c.minY + 250)
        let s1 = ["Văn bản (.txt)", "Markdown (.md)", "Python (.py)", "JSON (.json)", "HTML (.html)", "CSV (.csv)"]
        let s1x = p1.x + 380, s1y = menuPt(m1, 3, p1.x, p1.y).y - 22
        if t >= 1.7 && t < 3.35 { contextMenu(p1.x, p1.y, m1, hi: t >= 2.3 ? 3 : nil) }
        if t >= 2.4 && t < 3.35 { contextMenu(s1x, s1y, s1, hi: t >= 2.9 ? 1 : nil, width: 300) }
        // 2: bao-cao.docx → Chuyển sang PDF
        let d = ctr("bao-cao.docx")
        let m2 = ["Mở", "Mở bằng ▸", "-", "Nén thành .zip", "Chuyển sang PDF", "Chia sẻ link (tự xóa sau…) ▸", "Sao chép đường dẫn"]
        if t >= 4.7 && t < 5.75 { contextMenu(d.x + 10, d.y + 10, m2, hi: t >= 5.3 ? 4 : nil) }
        progressCard(t, 5.8, 7.1, "Đang chuyển sang PDF", "bao-cao.docx · trang 3/8", done: "Đã tạo bao-cao.pdf")
        // 3: hai ảnh → Nén
        let l = ctr("logo.png")
        let m3 = ["Mở", "-", "Nén 2 mục thành .zip", "Sao chép đường dẫn"]
        if t >= 7.9 && t < 8.2 { keyChip("⌘ + bấm", l.x, l.y + 120, t, 7.95) }
        if t >= 8.4 && t < 9.05 { contextMenu(l.x + 10, l.y + 10, m3, hi: t >= 8.8 ? 2 : nil) }
        progressCard(t, 9.2, 10.1, "Đang nén 2 mục", "anh-bia.png, logo.png", done: "Đã tạo Lưu trữ.zip")
        // 4: chia sẻ link
        let a = ctr("anh-bia.png")
        let m4 = ["Mở", "-", "Nén thành .zip", "Chia sẻ link (tự xóa sau…) ▸", "Sao chép đường dẫn"]
        let s4 = ["1 giờ", "6 giờ", "24 giờ", "2 ngày"], s4x = a.x + 390, s4y = menuPt(m4, 3, a.x + 10, a.y + 10).y - 22
        if t >= 11.2 && t < 12.3 { contextMenu(a.x + 10, a.y + 10, m4, hi: t >= 11.6 ? 3 : nil) }
        if t >= 11.7 && t < 12.3 { contextMenu(s4x, s4y, s4, hi: t >= 12.0 ? 2 : nil, width: 200) }
        let q = CGRect(x: 1300, y: 300, width: 480, height: 430)
        pop(t, 12.5, q) {
            card(q)
            qrCode(CGRect(x: q.midX - 110, y: q.minY + 46, width: 220, height: 220), seed: 11, pad: 16)
            text("✓ Đã chép link", q.midX, q.minY + 296, 26, .semibold, green, align: 1)
            text("Tự xoá sau 24 giờ", q.midX, q.minY + 340, 20, .regular, grey, align: 1)
        }
        pointer(t, [(0.6, CGPoint(x: 1000, y: 860)), (1.6, p1), (2.3, menuPt(m1, 3, p1.x, p1.y)), (2.9, menuPt(s1, 1, s1x, s1y, width: 300)),
                    (4.0, menuPt(s1, 1, s1x, s1y, width: 300)), (4.6, d), (5.3, menuPt(m2, 4, d.x + 10, d.y + 10)),
                    (7.8, CGPoint(x: ctr("anh-bia.png").x, y: ctr("anh-bia.png").y)), (8.3, l), (8.8, menuPt(m3, 2, l.x + 10, l.y + 10)),
                    (11.0, a), (11.6, menuPt(m4, 3, a.x + 10, a.y + 10)), (12.0, menuPt(s4, 2, s4x, s4y, width: 200))],
                clicks: [1.7, 3.3, 4.7, 5.7, 7.85, 7.95, 8.4, 9.0, 11.2, 12.3], show: (0.6, 13.6))
    },

    // Finder giống Windows
    Demo(id: "finder-tweaks", title: "Finder giống Windows", keys: "", app: "Finder", pre: "Dừng chuột trên file → xem thông tin",
         steps: ["Enter: mở file / vào thư mục (thay vì đổi tên)"], times: [0.4, 5.0], dur: 9) { t in
        let inside = t >= 6.1
        let c = window(mainWin, inside ? "Ảnh chuyến đi" : "Tải về", dark: true)
        let files = inside ? ["IMG_0001.jpg", "IMG_0002.jpg", "IMG_0003.jpg", "IMG_0004.jpg", "IMG_0005.jpg"]
                           : ["Ảnh chuyến đi", "video-du-lich.mov", "bao-cao.pdf", "anh-bia.png"]
        func pos(_ i: Int) -> CGPoint { CGPoint(x: c.minX + 60 + CGFloat(i) * 220, y: c.minY + 60) }
        for (i, f) in files.enumerated() {
            fileIcon(f, pos(i).x, pos(i).y, selected: !inside && i == 0 && t >= 5.2, alpha: inside ? easeOut(prog(t, 6.1 + Double(i) * 0.05, 6.4 + Double(i) * 0.05)) : 1)
        }
        let v = CGPoint(x: pos(1).x + 60, y: pos(1).y + 50), f = CGPoint(x: pos(0).x + 60, y: pos(0).y + 50)
        func tip(_ p: CGPoint, _ a: Double, _ b: Double, _ lines: [String]) {
            let r = CGRect(x: p.x + 30, y: p.y + 40, width: 400, height: 150)
            pop(t, a, r, out: b) {
                card(r, rad: 14)
                for (i, l) in lines.enumerated() { text(l, r.minX + 22, r.minY + 20 + CGFloat(i) * 40, i == 0 ? 22 : 19, i == 0 ? .semibold : .regular, i == 0 ? white : grey) }
            }
        }
        tip(v, 1.9, 3.3, ["video-du-lich.mov", "3,4 GB · 2:15 · 1920×1080", "Sửa: hôm qua 21:40"])
        tip(f, 4.0, 4.9, ["Ảnh chuyến đi", "128 mục · 840 MB", "Sửa: hôm nay 09:12"])
        pointer(t, [(0.8, CGPoint(x: 1000, y: 860)), (1.7, v), (3.5, v), (3.9, f)], clicks: [5.2], show: (0.8, 5.6))
        keyChip("↩ Enter", 960, 640, t, 5.9)
    },

    // Dock
    Demo(id: "dock", title: "Xem trước cửa sổ trên Dock", keys: "", app: "Safari", pre: "Rê chuột lên icon trên Dock",
         steps: ["Bấm ảnh để mở đúng cửa sổ · × để đóng", "Ô + mở cửa sổ mới"], times: [0.4, 3.6, 6.0], dur: 9.5) { t in
        let apps: [(String, CGColor)] = [("face.smiling", hex(0x3B82F6)), ("safari", hex(0x0EA5E9)), ("note.text", hex(0xFACC15)),
                                         ("envelope.fill", hex(0x3B82F6)), ("gearshape.fill", rgb(0.55, 0.55, 0.6)), ("list.clipboard", accent)]
        let dw = CGFloat(apps.count) * 100 + 30, dock = CGRect(x: (CGFloat(W) - dw) / 2, y: 860, width: dw, height: 110)
        if t >= 4.5 { _ = window(CGRect(x: 360, y: 120, width: 1200, height: 620), t >= 8.0 ? "Trang mới" : "GitHub", dark: false, body: rgb(0.99, 0.99, 0.98)) }
        if t >= 8.0 { pop(t, 8.0, CGRect(x: 360, y: 120, width: 1200, height: 620)) { _ = window(CGRect(x: 420, y: 160, width: 1100, height: 560), "Trang mới", dark: false, body: white) } }
        fillRR(dock, 28, rgb(1, 1, 1, 0.18)); strokeRR(dock, 28, rgb(1, 1, 1, 0.25))
        func icon(_ i: Int) -> CGRect { CGRect(x: dock.minX + 25 + CGFloat(i) * 100, y: dock.minY + 15, width: 80, height: 80) }
        for (i, a) in apps.enumerated() {
            fillRR(icon(i), 20, i == 4 ? rgb(0.85, 0.85, 0.88) : white)
            sym(a.0, icon(i).insetBy(dx: 16, dy: 16), a.1)
        }
        circle(CGPoint(x: icon(1).midX, y: dock.maxY - 6), 4, white)
        let titles = ["Apple", "GitHub", "Tài liệu Swift"], cols = [hex(0x6B7280), hex(0x24292F), hex(0xF97316)]
        let tw: CGFloat = 250, th: CGFloat = 160
        let pw = 4 * (tw + 20) + 20, pr = CGRect(x: max(40, icon(1).midX - pw / 2), y: 560, width: pw, height: th + 80).offsetBy(dx: 0, dy: 0)
        func thumb(_ i: Int) -> CGRect { CGRect(x: pr.minX + 20 + CGFloat(i) * (tw + 20), y: pr.minY + 20, width: tw, height: th) }
        for (a, b) in [(1.7, 4.4), (6.8, 7.9)] {
            pop(t, a, pr, out: b) {
                card(pr)
                for i in 0..<3 {
                    miniWindow(thumb(i), titles[i], cols[i])
                    if i == 1 && t < 4.3 && t > 3.3 {
                        strokeRR(thumb(i).insetBy(dx: -4, dy: -4), 12, accent, 4)
                        circle(CGPoint(x: thumb(i).maxX - 4, y: thumb(i).minY + 4), 14, rgb(0.3, 0.3, 0.33)); text("×", thumb(i).maxX - 4, thumb(i).minY - 11, 22, .bold, white, align: 1)
                    }
                }
                let n = thumb(3)
                C.saveGState(); C.setLineDash(phase: 0, lengths: [10, 8]); strokeRR(n, 12, rgb(1, 1, 1, 0.5), 3); C.restoreGState()
                text("+", n.midX, n.minY + 30, 64, .light, white, align: 1)
                text("Cửa sổ mới", n.midX, n.maxY + 8, 17, .medium, white, align: 1)
            }
        }
        pointer(t, [(0.6, CGPoint(x: 900, y: 600)), (1.5, CGPoint(x: icon(1).midX, y: icon(1).midY)),
                    (3.9, CGPoint(x: thumb(1).midX, y: thumb(1).midY)), (6.0, CGPoint(x: thumb(1).midX, y: thumb(1).midY)),
                    (6.6, CGPoint(x: icon(1).midX, y: icon(1).midY)), (7.5, CGPoint(x: thumb(3).midX, y: thumb(3).midY))],
                clicks: [4.2, 7.7], show: (0.6, 8.6))
    },

    // ⌘Tab
    Demo(id: "switcher", title: "⌘Tab có ảnh cửa sổ", keys: "", app: "Ghi chú", pre: "Giữ ⌘, bấm Tab để chọn cửa sổ",
         steps: ["⇧Tab lùi lại · ↑ ↓ đổi hàng", "Nhả ⌘: chuyển tới đúng cửa sổ đó"], times: [0.4, 3.6, 5.6], dur: 8.5) { t in
        let wins: [(String, String, CGColor)] = [("Ghi chú", "note.text", hex(0xFACC15)), ("Safari — GitHub", "safari", hex(0x0EA5E9)),
                                                 ("Mail", "envelope.fill", hex(0x3B82F6)), ("Xcode", "hammer.fill", hex(0x60A5FA)),
                                                 ("Finder — Tải về", "face.smiling", hex(0x3B82F6)), ("Safari — Apple", "safari", hex(0x0EA5E9)),
                                                 ("Figma", "paintpalette.fill", hex(0xF472B6)), ("Terminal", "terminal.fill", rgb(0.3, 0.3, 0.3))]
        let chosen = 6
        let front = t >= 5.9 ? chosen : 0
        _ = window(mainWin, wins[front].0, dark: front != 0)
        if front == 0 { _ = paper(mainWin, "Ghi chú", ["Việc cần làm", "•  Gửi báo giá", "•  Gọi anh Minh"]) }
        if front != 0 { pop(t, 5.9, mainWin) { miniWindow(mainWin.insetBy(dx: 0, dy: 0), "", wins[front].2, lines: 6) } }
        let sel = t < 1.2 ? 0 : t < 1.8 ? 1 : t < 2.4 ? 2 : t < 3.9 ? 3 : t < 4.6 ? 7 : 6
        let pr = CGRect(x: 280, y: 230, width: 1360, height: 560)
        pop(t, 1.15, pr, out: 5.6) {
            card(pr, rad: 24)
            for i in 0..<8 {
                let r = CGRect(x: pr.minX + 40 + CGFloat(i % 4) * 330, y: pr.minY + 40 + CGFloat(i / 4) * 260, width: 290, height: 180)
                if i == sel { fillRR(r.insetBy(dx: -14, dy: -14).offsetBy(dx: 0, dy: 20), 18, accentA(0.5)) }
                miniWindow(r, "", wins[i].2)
                sym(wins[i].1, CGRect(x: r.minX, y: r.maxY + 10, width: 30, height: 30), white)
                text(wins[i].0, r.minX + 40, r.maxY + 12, 19, .medium)
            }
        }
        heldKey("⌘", 760, 860, t, 0.8, 5.6)
        for (s, at) in [("Tab", 1.2), ("Tab", 1.8), ("Tab", 2.4), ("↓", 3.9), ("⇧Tab", 4.6)] { keyChip(s, 1000, 860, t, at) }
    },

    // Canh ổ cắm ngoài
    Demo(id: "drive", title: "Canh ổ cắm ngoài", keys: "", app: "Finder", pre: "Cắm ổ ngoài: biểu tượng xanh = rút ra an toàn",
         steps: ["Đang ghi: biểu tượng cam + thẻ tiến trình (kéo đi được)", "Xong: bấm Eject, đợi ghi xong mới tháo"],
         times: [0.4, 2.6, 6.6], dur: 11) { t in
        _ = window(mainWin, "SSD 240", dark: true)
        let writing = t >= 2.4 && t < 6.3, gone = t >= 9.0
        let ip = CGRect(x: CGFloat(W) - 262, y: 5, width: 30, height: 28)
        if !gone {
            sym(writing ? "externaldrive.fill.badge.exclamationmark" : "externaldrive.fill.badge.checkmark", ip, writing ? orange : green)
            if t > 0.8 && t < 2.4 { ripple(CGPoint(x: ip.midX, y: ip.midY), (t - 0.8).truncatingRemainder(dividingBy: 0.8) / 0.8) }
        }
        let from = CGRect(x: 1340, y: 60, width: 540, height: 140), to = CGRect(x: 1340, y: 560, width: 540, height: 140)
        let drag = ease(prog(t, 4.4, 5.3))
        let r = CGRect(x: from.minX, y: lerp(from.minY, to.minY, drag), width: from.width, height: from.height)
        let eject = CGRect(x: r.maxX - 160, y: r.maxY - 62, width: 136, height: 44)
        pop(t, 2.5, from, out: 8.9) {
            C.translateBy(x: 0, y: r.minY - from.minY)
            card(from)
            let done = t >= 6.3, waiting = t >= 7.7
            sym(done ? "checkmark.circle.fill" : "externaldrive.fill", CGRect(x: from.minX + 22, y: from.minY + 22, width: 34, height: 34), done ? green : orange)
            text(waiting ? "Chờ để Eject · SSD 240" : done ? "Xong · SSD 240" : "Đang ghi vào SSD 240", from.minX + 70, from.minY + 24, 22, .semibold)
            if waiting {
                text("Đợi ghi xong và không app nào mở file trên ổ…", from.minX + 70, from.minY + 60, 17, .regular, grey)
                bar(CGRect(x: from.minX + 22, y: from.maxY - 34, width: from.width - 44, height: 10), prog(t, 7.7, 8.8), orange)
            } else if done {
                text("video-du-lich.mov · 3,4 GB", from.minX + 70, from.minY + 60, 17, .regular, grey)
                button(CGRect(x: from.maxX - 160, y: from.maxY - 62, width: 136, height: 44), "Eject", pressed: t >= 7.6 && t < 7.75, symbol: "eject.fill", color: accent)
            } else {
                let f = ease(prog(t, 2.6, 6.2))
                text(String(format: "video-du-lich.mov · %.1f / 3,4 GB · 182 MB/s", 3.4 * f), from.minX + 70, from.minY + 60, 17, .regular, grey)
                bar(CGRect(x: from.minX + 22, y: from.maxY - 34, width: from.width - 44, height: 10), f, orange)
            }
        }
        pointer(t, [(3.6, CGPoint(x: 1000, y: 700)), (4.3, CGPoint(x: from.midX, y: from.minY + 40)), (5.3, CGPoint(x: to.midX, y: to.minY + 40)),
                    (7.4, CGPoint(x: eject.midX - 8, y: eject.midY - 4))], clicks: [7.6], show: (3.6, 8.2))
        toast("Đã tháo SSD 240 · có thể rút ra", t, 9.0, y: 780)
    },

    // Gõ tắt
    Demo(id: "snippets", title: "Gõ tắt", keys: "", app: "Mail", pre: "Gõ chữ tắt, vd ;mail → tự thay bằng nội dung",
         steps: ["{date} chèn ngày hôm nay", "Đặt chữ tắt: menu 📋 → Gõ tắt…"], times: [0.4, 3.6, 6.4], dur: 10) { t in
        let c = window(mainWin, "Thư mới", dark: false, body: rgb(0.99, 0.99, 0.98))
        text("Đến:  anh.minh@example.com", c.minX + 50, c.minY + 30, 24, .regular, grey)
        text("Chủ đề:  Gửi lại thông tin", c.minX + 50, c.minY + 74, 24, .regular, grey)
        C.setFillColor(rgb(0, 0, 0, 0.08)); C.fill(CGRect(x: c.minX + 40, y: c.minY + 120, width: c.width - 80, height: 2))
        func typed(_ full: String, _ a: Double, _ b: Double) -> String { String(full.prefix(Int(Double(full.count) * prog(t, a, b)))) }
        let l1 = t >= 2.2 ? "lan.nguyen@example.com" : typed(";mail", 0.9, 1.8)
        let l2 = t >= 5.0 ? "11/12/2026" : typed(";ngay", 3.9, 4.7)
        let y1 = c.minY + 160, y2 = c.minY + 220
        let w1 = text("Email của em: ", c.minX + 50, y1, 30, .regular, ink).width
        if t >= 2.2 && t < 2.8 { fillRR(CGRect(x: c.minX + 46 + w1, y: y1, width: textW(l1, 30) + 8, height: 42), 6, accentA(0.25 * (1 - prog(t, 2.2, 2.8)) * 2)) }
        text(l1, c.minX + 50 + w1, y1, 30, .regular, ink)
        var caret = CGPoint(x: c.minX + 52 + w1 + textW(l1, 30), y: y1)
        if t >= 3.4 {
            let w2 = text("Ngày gửi: ", c.minX + 50, y2, 30, .regular, ink).width
            if t >= 5.0 && t < 5.6 { fillRR(CGRect(x: c.minX + 46 + w2, y: y2, width: textW(l2, 30) + 8, height: 42), 6, accentA(0.25 * (1 - prog(t, 5.0, 5.6)) * 2)) }
            text(l2, c.minX + 50 + w2, y2, 30, .regular, ink)
            caret = CGPoint(x: c.minX + 52 + w2 + textW(l2, 30), y: y2)
        }
        if Int(t * 2) % 2 == 0 && t < 6.4 { C.setFillColor(accent); C.fill(CGRect(x: caret.x, y: caret.y + 4, width: 3, height: 36)) }
        let r = CGRect(x: 1060, y: 250, width: 720, height: 470)
        pop(t, 6.5, r) {
            card(r)
            text("Gõ tắt", r.minX + 28, r.minY + 24, 26, .bold)
            text("Bật gõ tắt", r.maxX - 110, r.minY + 30, 19, .regular, white, align: 2)
            fillRR(CGRect(x: r.maxX - 88, y: r.minY + 26, width: 60, height: 32), 16, green); circle(CGPoint(x: r.maxX - 44, y: r.minY + 42), 13, white)
            for (i, p) in [(";mail", "lan.nguyen@example.com"), (";ngay", "{date}"), (";dc", "12 Nguyễn Huệ, Q.1, TP.HCM"), (";ky", "Trân trọng, Lan")].enumerated() {
                let y = r.minY + 90 + CGFloat(i) * 62
                fillRR(CGRect(x: r.minX + 20, y: y, width: r.width - 40, height: 52), 10, rgb(1, 1, 1, 0.06))
                text(p.0, r.minX + 40, y + 12, 22, .semibold, accent, mono: true)
                text("→  " + p.1, r.minX + 190, y + 12, 22, .regular)
            }
            text("Nên bắt đầu bằng dấu ; · {date} ngày, {time} giờ", r.minX + 28, r.maxY - 52, 18, .regular, grey)
        }
    },

    // Mở đầu cho video tổng quan
    Demo(id: "intro", title: "", keys: "", steps: [], dur: 3) { t in
        let a = easeOut(prog(t, 0.2, 0.9)), s = CGFloat(spring(prog(t, 0.2, 1.0)))
        faded(a) {
            if let logo = NSImage(contentsOfFile: "assets/logo.png") {
                let r = CGRect(x: CGFloat(W) / 2 - 170 * s, y: 250 + 170 * (1 - s), width: 340 * s, height: 340 * s)
                logo.draw(in: r, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            text("ClipStack", CGFloat(W) / 2, 620, 84, .heavy, white, align: 1)
            text("Mọi tính năng trong chưa tới hai phút", CGFloat(W) / 2, 730, 34, .medium, rgb(1, 1, 1, 0.75), align: 1)
        }
    },

    // Bật quyền trong Cài đặt hệ thống (chữ lấy đúng từ macOS tiếng Việt)
    Demo(id: "setup", title: "Bật quyền cho ClipStack", keys: "", app: "Cài đặt hệ thống",
         pre: "Mở Cài đặt hệ thống → Quyền riêng tư & Bảo mật",
         steps: ["Kéo xuống, chọn Trợ năng → bật ClipStack",
                 "Quay lại, chọn Bản ghi âm thanh hệ thống & màn hình → bật ClipStack",
                 "Bấm Thoát & mở lại để quyền có hiệu lực",
                 "Cài đặt chung → Mục đăng nhập & Phần mở rộng",
                 "Phần mở rộng: bấm ⓘ cạnh ClipStack Finder → bật → Xong",
                 "Mẹo: nút Cấp quyền trong ClipStack mở thẳng các trang này"],
         times: [0.4, 3.0, 9.0, 14.2, 16.8, 20.6, 25.0], dur: 28.5) { t in
        let k = t < 1.6 ? 3 : t < 4.4 ? 0 : t < 9.4 ? 1 : t < 10.6 ? 0 : t < 17.4 ? 2 : t < 18.8 ? 3 : 4
        let off: CGFloat = k == 0 ? 520 * CGFloat(ease(prog(t, 2.3, 3.4))) : 0
        let on = (a: ease(prog(t, 7.9, 8.15)), s: ease(prog(t, 13.6, 13.85)), f: ease(prog(t, 23.0, 23.25)))
        setWin(k, t, off, on)
        let touch = (t >= 5.9 && t < 7.9) || (t >= 12.1 && t < 13.6)
        if touch { touchSheet(t) }
        if t >= 14.1 && t < 16.1 { quitAlert(pressed: t >= 16.0) }
        if t >= 21.7 && t < 24.5 { finderSheet(on.f, pressed: t >= 24.4) }
        toast("Đã bật đủ quyền cho ClipStack", t, 25.0, y: 60)
        let p0 = SetUI.rowPt(0, "Trợ năng", 520), p1 = SetUI.rowPt(0, "Bản ghi âm thanh hệ thống & màn hình", 520)
        pointer(t, [(0.4, CGPoint(x: 960, y: 700)), (1.3, SetUI.sidePt("Quyền riêng tư & Bảo mật")), (2.2, SetUI.sidePt("Quyền riêng tư & Bảo mật")),
                    (4.1, p0), (4.5, p0), (5.6, SetUI.togPt(1, 0)), (7.9, SetUI.togPt(1, 0)),
                    (9.1, SetUI.backPt), (9.5, SetUI.backPt), (10.3, p1), (10.7, p1),
                    (11.8, SetUI.togPt(2, 0)), (14.3, SetUI.togPt(2, 0)), (15.7, SetUI.quitPt), (16.1, SetUI.quitPt),
                    (17.1, SetUI.sidePt("Cài đặt chung")), (17.5, SetUI.sidePt("Cài đặt chung")),
                    (18.5, SetUI.rowPt(3, "Mục đăng nhập & Phần mở rộng", 0)), (18.9, SetUI.rowPt(3, "Mục đăng nhập & Phần mở rộng", 0)),
                    (21.4, SetUI.infoPt), (21.8, SetUI.infoPt), (22.7, SetUI.sheetTogPt), (23.2, SetUI.sheetTogPt),
                    (24.1, SetUI.sheetDonePt)],
                clicks: [1.6, 4.4, 5.9, 9.4, 10.6, 12.1, 16.0, 17.4, 18.8, 21.7, 23.0, 24.4], show: (0.4, 25.2))
    },
]

// MARK: Cài đặt hệ thống (cảnh bật quyền)
struct SRow { var i: String; var c: Int; var t: String; var s = ""; var n = ""; var tog: Double? = nil; var info = false; var chev = true }
let setOrange = hex(0xE8682A)
enum SetUI {
    static let win = CGRect(x: 230, y: 150, width: 1460, height: 830)
    static let cx = win.minX + 400, cw = win.width - 400
    static let bodyTop = win.minY + 80
    static let gx = cx + 40, gw = cw - 80
    static let mid = CGPoint(x: cx + cw / 2, y: 470)
    static let titles = ["Quyền riêng tư & Bảo mật", "Trợ năng", "Bản ghi âm thanh hệ thống & màn hình", "Cài đặt chung", "Mục đăng nhập & Phần mở rộng"]
    static let side: [(String, Int, String)?] = [("wifi", 0x0A84FF, "Wi‑Fi"), ("network", 0x0A84FF, "Mạng"), nil,
        ("gearshape.fill", 0x8E8E93, "Cài đặt chung"), ("accessibility", 0x0A84FF, "Trợ năng"), ("circle.lefthalf.filled", 0x1C1C1E, "Giao diện"),
        ("sun.max.fill", 0x0A84FF, "Màn hình"), nil, ("bell.badge.fill", 0xFF3B30, "Thông báo"), ("speaker.wave.2.fill", 0xFF2D55, "Âm thanh"),
        ("moon.fill", 0x5E5CE6, "Tập trung"), ("hourglass", 0x5E5CE6, "Thời gian sử dụng"), nil,
        ("lock.fill", 0x1C1C1E, "Màn hình khóa"), ("hand.raised.fill", 0x0A84FF, "Quyền riêng tư & Bảo mật"),
        ("touchid", 0xFF3B30, "Touch ID & Mật khẩu"), ("person.2.fill", 0x0A84FF, "Người dùng & Nhóm")]
    static func sideRects() -> [(String, Int, String, CGRect)] {
        var y = win.minY + 124, out: [(String, Int, String, CGRect)] = []
        for s in side { if let s { out.append((s.0, s.1, s.2, CGRect(x: win.minX + 14, y: y, width: 372, height: 44))); y += 46 } else { y += 18 } }
        return out
    }
    static func sidePt(_ name: String) -> CGPoint { let r = sideRects().first { $0.2 == name }!.3; return CGPoint(x: r.minX + 150, y: r.midY) }
    /// Phần đầu của từng trang: (thẻ lớn?, dòng giới thiệu, các nhóm)
    static func pane(_ k: Int, _ on: (a: Double, s: Double, f: Double)) -> ((String, Int, String, String)?, [String], [(String, [SRow])]) {
        switch k {
        case 0: return (("hand.raised.fill", 0x0A84FF, "Quyền riêng tư", "Kiểm soát những ứng dụng có thể truy cập vào dữ liệu, vị trí, camera và micrô của bạn."), [], [
            ("", [SRow(i: "location.fill", c: 0x0A84FF, t: "Dịch vụ định vị", n: "9")]),
            ("", [SRow(i: "photo.fill", c: 0xFF9F0A, t: "Ảnh", s: "1 truy cập đầy đủ"), SRow(i: "person.crop.circle.fill", c: 0x8E8E93, t: "Danh bạ", s: "Không có"),
                  SRow(i: "calendar", c: 0xFF3B30, t: "Lịch", s: "Không có"), SRow(i: "list.bullet", c: 0xFF9F0A, t: "Lời nhắc", s: "Không có"),
                  SRow(i: "folder.fill", c: 0x32ADE6, t: "Tệp & Thư mục", s: "16 ứng dụng")]),
            ("", [SRow(i: "record.circle", c: 0xFF3B30, t: "Bản ghi âm thanh hệ thống & màn hình", n: "8"),
                  SRow(i: "antenna.radiowaves.left.and.right", c: 0x0A84FF, t: "Bluetooth", n: "3"), SRow(i: "video.fill", c: 0x8E8E93, t: "Camera", n: "1"),
                  SRow(i: "mic.fill", c: 0xFF9F0A, t: "Micrô", n: "2"), SRow(i: "keyboard", c: 0x8E8E93, t: "Theo dõi đầu vào", n: "1"),
                  SRow(i: "accessibility", c: 0x0A84FF, t: "Trợ năng", n: "5"), SRow(i: "gearshape.2.fill", c: 0x8E8E93, t: "Tự động hóa", n: "4")])])
        case 1: return (nil, ["Cho phép các ứng dụng bên dưới điều khiển máy tính của bạn."], [
            ("", [SRow(i: "doc.on.clipboard.fill", c: 0x7B5CFA, t: "ClipStack", tog: on.a, chev: false),
                  SRow(i: "terminal.fill", c: 0x1C1C1E, t: "Terminal", tog: 1, chev: false)])])
        case 2: return (nil, ["Cho phép các ứng dụng bên dưới ghi nội dung màn hình và âm thanh của bạn",
                              "ngay cả khi đang sử dụng các ứng dụng khác."], [
            ("Bản ghi âm thanh hệ thống & màn hình", [SRow(i: "doc.on.clipboard.fill", c: 0x7B5CFA, t: "ClipStack", tog: on.s, chev: false),
                                                     SRow(i: "play.rectangle.fill", c: 0x0A84FF, t: "QuickTime Player", tog: 1, chev: false)])])
        case 3: return (("gearshape.fill", 0x8E8E93, "Cài đặt chung", "Quản lý thiết lập chung, cập nhật phần mềm và dung lượng của máy Mac."), [], [
            ("", [SRow(i: "laptopcomputer", c: 0x8E8E93, t: "Giới thiệu"), SRow(i: "gear.badge", c: 0x8E8E93, t: "Cập nhật phần mềm"),
                  SRow(i: "internaldrive.fill", c: 0x8E8E93, t: "Dung lượng")]),
            ("", [SRow(i: "dot.radiowaves.left.and.right", c: 0x0A84FF, t: "AirDrop & Handoff"),
                  SRow(i: "list.bullet.rectangle.fill", c: 0x8E8E93, t: "Mục đăng nhập & Phần mở rộng")]),
            ("", [SRow(i: "globe", c: 0x0A84FF, t: "Ngôn ngữ & Vùng"), SRow(i: "calendar.badge.clock", c: 0x0A84FF, t: "Ngày & Giờ")])])
        default: return (nil, [], [
            ("Mở khi đăng nhập", [SRow(i: "doc.on.clipboard.fill", c: 0x7B5CFA, t: "ClipStack", s: "Ứng dụng", chev: false)]),
            ("Phần mở rộng", [SRow(i: "contextualmenu.and.cursorarrow", c: 0x7B5CFA, t: "ClipStack Finder", info: true, chev: false),
                              SRow(i: "photo.fill", c: 0xFF9F0A, t: "Ảnh", info: true, chev: false),
                              SRow(i: "note.text", c: 0xFFCC00, t: "Ghi chú", info: true, chev: false)])])
        }
    }
    /// Vị trí các dòng (chưa trừ cuộn)
    static func layout(_ k: Int, _ on: (a: Double, s: Double, f: Double) = (0, 0, 0)) -> (heroY: CGFloat, rows: [(SRow, CGRect)], cards: [CGRect], heads: [(String, CGFloat)]) {
        let (hero, sum, gs) = pane(k, on)
        var y = bodyTop + 24
        let heroY = y
        if hero != nil { y += 140 }
        y += CGFloat(sum.count) * 28 + (sum.isEmpty ? 0 : 20)
        var rows: [(SRow, CGRect)] = [], cards: [CGRect] = [], heads: [(String, CGFloat)] = []
        for (h, rs) in gs {
            if !h.isEmpty { heads.append((h, y)); y += 42 }
            let y0 = y
            for r in rs { let hh: CGFloat = r.s.isEmpty ? 64 : 84; rows.append((r, CGRect(x: gx, y: y, width: gw, height: hh))); y += hh }
            cards.append(CGRect(x: gx, y: y0, width: gw, height: y - y0)); y += 24
        }
        return (heroY, rows, cards, heads)
    }
    static func rowPt(_ k: Int, _ title: String, _ off: CGFloat) -> CGPoint {
        let r = layout(k).rows.first { $0.0.t == title }!.1; return CGPoint(x: r.minX + 260, y: r.midY - off)
    }
    static func togPt(_ k: Int, _ i: Int) -> CGPoint { let r = layout(k).rows[i].1; return CGPoint(x: r.maxX - 52, y: r.midY) }
    static var infoPt: CGPoint { let r = layout(4).rows[1].1; return CGPoint(x: r.maxX - 36, y: r.midY) }
    static let backPt = CGPoint(x: cx + 42, y: win.minY + 40)
    static let quitBox = CGRect(x: mid.x - 290, y: 270, width: 580, height: 380)
    static var quitPt: CGPoint { CGPoint(x: quitBox.midX, y: quitBox.maxY - 128 + 24) }
    static let finderBox = CGRect(x: mid.x - 330, y: 300, width: 660, height: 320)
    static var sheetTogPt: CGPoint { CGPoint(x: finderBox.maxX - 82, y: finderBox.minY + 156) }
    static var sheetDonePt: CGPoint { CGPoint(x: finderBox.maxX - 90, y: finderBox.maxY - 48) }
}
func toggleSwitch(_ c: CGPoint, _ on: Double) {
    let r = CGRect(x: c.x - 30, y: c.y - 17, width: 60, height: 34)
    fillRR(r, 17, on > 0.5 ? setOrange : rgb(0.85, 0.85, 0.87))
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: rgb(0, 0, 0, 0.25))
    circle(CGPoint(x: r.minX + 17 + CGFloat(on) * 26, y: r.midY), 14, white); C.restoreGState()
}
func appIcon(_ s: String, _ c: Int, _ r: CGRect) {
    fillRR(r, r.width * 0.24, hex(c)); sym(s, r.insetBy(dx: r.width * 0.2, dy: r.width * 0.2), white)
}
func lightButton(_ r: CGRect, _ label: String, primary: Bool, pressed: Bool = false) {
    fillRR(r, r.height / 2, primary ? (pressed ? hex(0xC4541F) : setOrange) : rgb(0, 0, 0, pressed ? 0.16 : 0.08))
    text(label, r.midX, r.minY + r.height * 0.22, r.height * 0.42, .medium, primary ? white : ink, align: 1)
}
func setWin(_ k: Int, _ t: Double, _ off: CGFloat, _ on: (a: Double, s: Double, f: Double)) {
    let w = SetUI.win
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 24), blur: 60, color: rgb(0, 0, 0, 0.5))
    fillRR(w, 22, rgb(0.965, 0.965, 0.97)); C.restoreGState()
    // thanh bên
    C.saveGState(); rr(w, 22); C.clip(); C.setFillColor(rgb(0.92, 0.92, 0.94)); C.fill(CGRect(x: w.minX, y: w.minY, width: 400, height: w.height)); C.restoreGState()
    lights(w.minX + 26, w.minY + 26)
    fillRR(CGRect(x: w.minX + 18, y: w.minY + 62, width: 364, height: 42), 10, rgb(0, 0, 0, 0.06))
    sym("magnifyingglass", CGRect(x: w.minX + 30, y: w.minY + 72, width: 22, height: 22), grey)
    text("Tìm kiếm", w.minX + 60, w.minY + 70, 19, .regular, grey)
    let selName = k >= 3 ? "Cài đặt chung" : "Quyền riêng tư & Bảo mật"
    for (i, c, name, r) in SetUI.sideRects() {
        let sel = name == selName
        if sel { fillRR(r, 12, setOrange) }
        appIcon(i, c, CGRect(x: r.minX + 10, y: r.minY + 6, width: 32, height: 32))
        text(name, r.minX + 54, r.minY + 10, 19, .regular, sel ? white : ink)
    }
    // thanh công cụ
    fillRR(CGRect(x: SetUI.cx + 14, y: w.minY + 18, width: 110, height: 44), 22, rgb(1, 1, 1))
    sym("chevron.left", CGRect(x: SetUI.cx + 32, y: w.minY + 29, width: 22, height: 22), k == 1 || k == 2 || k == 4 ? ink : grey)
    sym("chevron.right", CGRect(x: SetUI.cx + 84, y: w.minY + 29, width: 22, height: 22), grey)
    text(SetUI.titles[k], SetUI.cx + 144, w.minY + 24, 25, .bold, ink)
    // nội dung
    let body = CGRect(x: SetUI.cx, y: SetUI.bodyTop, width: SetUI.cw, height: w.maxY - SetUI.bodyTop - 14)
    C.saveGState(); C.clip(to: body); C.translateBy(x: 0, y: -off)
    let (hero, sum, _) = SetUI.pane(k, on)
    let L = SetUI.layout(k, on)
    if let h = hero {
        let r = CGRect(x: SetUI.gx, y: L.heroY, width: SetUI.gw, height: 116)
        fillRR(r, 16, rgb(1, 1, 1)); appIcon(h.0, h.1, CGRect(x: r.minX + 22, y: r.minY + 24, width: 52, height: 52))
        text(h.2, r.minX + 96, r.minY + 20, 23, .semibold, ink)
        text(h.3, r.minX + 96, r.minY + 56, 18, .regular, rgb(0.45, 0.45, 0.5))
    }
    for (i, l) in sum.enumerated() { text(l, SetUI.gx + 6, SetUI.bodyTop + 24 + CGFloat(i) * 28, 19, .regular, rgb(0.35, 0.35, 0.4)) }
    for (h, y) in L.heads { text(h, SetUI.gx + 6, y + 6, 20, .bold, ink) }
    for c in L.cards { fillRR(c, 16, rgb(1, 1, 1)) }
    for (n, (r, rect)) in L.rows.enumerated() {
        if n > 0 && L.rows[n - 1].1.maxY == rect.minY { C.setFillColor(rgb(0, 0, 0, 0.08)); C.fill(CGRect(x: rect.minX + 76, y: rect.minY, width: rect.width - 96, height: 1)) }
        appIcon(r.i, r.c, CGRect(x: rect.minX + 20, y: rect.midY - 19, width: 38, height: 38))
        text(r.t, rect.minX + 76, rect.minY + (r.s.isEmpty ? 19 : 14), 21, .regular, ink)
        if !r.s.isEmpty { text(r.s, rect.minX + 76, rect.minY + 46, 18, .regular, rgb(0.5, 0.5, 0.55)) }
        if !r.n.isEmpty { text(r.n, rect.maxX - 52, rect.minY + 19, 21, .regular, rgb(0.5, 0.5, 0.55), align: 2) }
        if r.chev { sym("chevron.right", CGRect(x: rect.maxX - 40, y: rect.midY - 10, width: 18, height: 20), rgb(0.7, 0.7, 0.74)) }
        if let tg = r.tog { toggleSwitch(CGPoint(x: rect.maxX - 52, y: rect.midY), tg) }
        if r.info { sym("info.circle", CGRect(x: rect.maxX - 50, y: rect.midY - 14, width: 28, height: 28), rgb(0.45, 0.45, 0.5)) }
    }
    C.restoreGState()
}
func dimContent() {
    C.saveGState(); rr(SetUI.win, 22); C.clip(); C.setFillColor(rgb(0, 0, 0, 0.18)); C.fill(SetUI.win); C.restoreGState()
}
func sheetBox(_ r: CGRect) {
    C.saveGState(); C.setShadow(offset: CGSize(width: 0, height: 20), blur: 50, color: rgb(0, 0, 0, 0.35))
    fillRR(r, 24, rgb(0.975, 0.975, 0.98)); C.restoreGState()
}
func touchSheet(_ t: Double) {
    dimContent()
    let r = CGRect(x: SetUI.mid.x - 280, y: 300, width: 560, height: 260)
    sheetBox(r)
    let pulse = 0.55 + 0.45 * abs(sin(t * 3))
    sym("touchid", CGRect(x: r.midX - 34, y: r.minY + 30, width: 68, height: 68), hex(0xFF3B30), alpha: pulse)
    text("Cài đặt hệ thống muốn thay đổi quyền.", r.midX, r.minY + 116, 21, .semibold, ink, align: 1)
    text("Chạm Touch ID hoặc nhập mật khẩu để cho phép.", r.midX, r.minY + 150, 18, .regular, rgb(0.4, 0.4, 0.45), align: 1)
    lightButton(CGRect(x: r.minX + 40, y: r.maxY - 64, width: 230, height: 42), "Dùng mật khẩu…", primary: false)
    lightButton(CGRect(x: r.maxX - 270, y: r.maxY - 64, width: 230, height: 42), "Hủy", primary: false)
}
func quitAlert(pressed: Bool) {
    dimContent()
    let r = SetUI.quitBox
    sheetBox(r)
    appIcon("doc.on.clipboard.fill", 0x7B5CFA, CGRect(x: r.midX - 32, y: r.minY + 28, width: 64, height: 64))
    text("“ClipStack” không thể ghi nội dung của màn hình", r.midX, r.minY + 108, 20, .semibold, ink, align: 1)
    text("của bạn cho đến khi bạn thoát ứng dụng.", r.midX, r.minY + 136, 20, .semibold, ink, align: 1)
    text("Bạn có thể chọn thoát “ClipStack” ngay bây giờ", r.midX, r.minY + 176, 17, .regular, rgb(0.4, 0.4, 0.45), align: 1)
    text("hoặc tự thực hiện sau.", r.midX, r.minY + 200, 17, .regular, rgb(0.4, 0.4, 0.45), align: 1)
    lightButton(CGRect(x: r.minX + 40, y: r.maxY - 128, width: r.width - 80, height: 48), "Thoát & mở lại", primary: true, pressed: pressed)
    lightButton(CGRect(x: r.minX + 40, y: r.maxY - 68, width: r.width - 80, height: 48), "Sau", primary: false)
}
func finderSheet(_ on: Double, pressed: Bool) {
    dimContent()
    let r = SetUI.finderBox
    sheetBox(r)
    appIcon("contextualmenu.and.cursorarrow", 0x7B5CFA, CGRect(x: r.minX + 30, y: r.minY + 28, width: 52, height: 52))
    text("ClipStack Finder", r.minX + 98, r.minY + 30, 23, .bold, ink)
    text("Phần mở rộng", r.minX + 98, r.minY + 62, 17, .regular, rgb(0.45, 0.45, 0.5))
    let row = CGRect(x: r.minX + 30, y: r.minY + 120, width: r.width - 60, height: 72)
    fillRR(row, 14, rgb(1, 1, 1))
    sym("folder.fill", CGRect(x: row.minX + 20, y: row.minY + 18, width: 36, height: 36), hex(0x32ADE6))
    text("ClipStackFinder", row.minX + 74, row.minY + 12, 21, .regular, ink)
    text("Finder", row.minX + 74, row.minY + 40, 16, .regular, rgb(0.5, 0.5, 0.55))
    toggleSwitch(CGPoint(x: row.maxX - 52, y: row.midY), on)
    lightButton(CGRect(x: r.maxX - 150, y: r.maxY - 70, width: 120, height: 44), "Xong", primary: true, pressed: pressed)
}
