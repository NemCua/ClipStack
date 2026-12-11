// Chuyển PDF ↔ Word, chạy hoàn toàn trên máy (không cần cài Word).
// PDF → Word: lấy chữ thật (font, cỡ, đậm/nghiêng, màu), ghép dòng thành đoạn, đoán căn lề / thụt lề,
//   lấy ảnh trong trang đặt đúng thứ tự; trang chỉ là ảnh scan thì quét chữ (OCR). Không giữ được bảng biểu phức tạp.
// Word → PDF: đọc .docx/.doc/.rtf/.odt bằng bộ đọc của macOS rồi dàn trang khổ giấy của file.

import AppKit
import PDFKit
import Vision

enum DocConvert {
    static let wordExts: Set<String> = ["docx", "doc", "rtf", "odt"]

    /// clipstack://convert?to=docx|pdf&p=...
    static func handle(_ u: URL) {
        let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let to = items.first { $0.name == "to" }?.value ?? ""
        let files = items.filter { $0.name == "p" }.compactMap(\.value).map { URL(fileURLWithPath: $0) }
        run(files, to: to)
    }

    static func run(_ files: [URL], to: String) {
        guard !files.isEmpty else { return }
        let what = to == "pdf" ? "PDF" : "Word"
        let task = TaskProgress.start("Đang chuyển sang \(what)",
                                      detail: files.count > 1 ? "1/\(files.count) · \(files[0].lastPathComponent)" : files[0].lastPathComponent,
                                      value: files.count > 1 ? 0 : nil, file: files[0])
        DispatchQueue.global(qos: .userInitiated).async {
            var outs: [URL] = [], errs: [String] = []
            for (i, f) in files.enumerated() {
                if files.count > 1 { task.update(Double(i) / Double(files.count), detail: "\(i + 1)/\(files.count) · \(f.lastPathComponent)") }
                do { outs.append(to == "pdf" ? try wordToPDF(f) : try pdfToWord(f)) }
                catch { errs.append("\(f.lastPathComponent): \(error.localizedDescription)"); appLog("convert lỗi \(f.path): \(error)") }
            }
            if errs.isEmpty {
                task.update(1, detail: outs.count == 1 ? outs[0].lastPathComponent : "\(outs.count) file")
                task.finish(outs.count == 1 ? "Đã tạo file \(what)" : "Đã chuyển \(outs.count) file")
            } else {
                task.update(nil, detail: errs.joined(separator: "; "))
                task.fail(outs.isEmpty ? "Không chuyển được" : "Chuyển được \(outs.count)/\(files.count) file")
            }
            DispatchQueue.main.async { if !outs.isEmpty { NSWorkspace.shared.activateFileViewerSelecting(outs) } }
        }
    }

    struct Fail: LocalizedError { let errorDescription: String?; init(_ s: String) { errorDescription = s } }

    /// Tên file ra cạnh file gốc, trùng thì thêm (2), (3)…
    static func outURL(_ src: URL, ext: String) -> URL {
        let dir = src.deletingLastPathComponent(), base = src.deletingPathExtension().lastPathComponent
        var u = dir.appendingPathComponent("\(base).\(ext)")
        var n = 2
        while FileManager.default.fileExists(atPath: u.path) {
            u = dir.appendingPathComponent("\(base) (\(n)).\(ext)"); n += 1
        }
        return u
    }

    // MARK: - Word → PDF

    static let soffice = "/Applications/LibreOffice.app/Contents/MacOS/soffice"

    /// Có LibreOffice thì nhờ nó chuyển (giữ bảng, đầu/chân trang, chữ quanh ảnh… chuẩn hơn); lỗi thì dùng bộ chuyển có sẵn
    static func wordToPDF(_ src: URL) throws -> URL {
        if FileManager.default.isExecutableFile(atPath: soffice) {
            do { return try libreOfficePDF(src) } catch { appLog("LibreOffice chuyển lỗi, dùng bộ có sẵn: \(error)") }
        }
        return try builtinWordToPDF(src)
    }

    private static func libreOfficePDF(_ src: URL) throws -> URL {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("lo-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        // hồ sơ riêng: chạy được cả khi LibreOffice đang mở, và lần sau khởi động nhanh hơn
        let profile = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipStack/lo-profile", isDirectory: true)
        let p = Process()
        p.executableURL = URL(fileURLWithPath: soffice)
        p.arguments = ["-env:UserInstallation=\(profile.absoluteString)", "--headless", "--norestore",
                       "--convert-to", "pdf", "--outdir", tmp.path, src.path]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try p.run()
        let deadline = Date().addingTimeInterval(180)
        while p.isRunning && Date() < deadline { Thread.sleep(forTimeInterval: 0.2) }
        if p.isRunning { p.terminate(); throw Fail("LibreOffice chạy quá lâu") }
        let made = tmp.appendingPathComponent(src.deletingPathExtension().lastPathComponent + ".pdf")
        guard p.terminationStatus == 0, fm.fileExists(atPath: made.path) else { throw Fail("LibreOffice không tạo được PDF") }
        let out = outURL(src, ext: "pdf")
        try fm.moveItem(at: made, to: out)
        return out
    }

    private static func builtinWordToPDF(_ src: URL) throws -> URL {
        var attrs: NSDictionary?
        // .docx: bộ đọc của macOS bỏ qua ảnh → tạm thay ảnh bằng chữ giữ chỗ, đọc xong đặt ảnh lại
        let prep = src.pathExtension.lowercased() == "docx" ? (try? extractImages(src)) : nil
        defer { if let prep { try? FileManager.default.removeItem(at: prep.dir) } }
        let read = try NSAttributedString(url: prep?.docx ?? src, options: [:], documentAttributes: &attrs)
        let text = NSMutableAttributedString(attributedString: read)
        for (n, img) in (prep?.images ?? []).reversed() {
            let r = (text.string as NSString).range(of: marker(n))
            guard r.location != NSNotFound else { continue }
            let att = NSTextAttachment()
            att.image = img.image
            att.bounds = CGRect(origin: .zero, size: img.size)
            let s = NSMutableAttributedString(attachment: att)
            s.addAttributes(text.attributes(at: r.location, effectiveRange: nil).filter { $0.key == .paragraphStyle }, range: NSRange(location: 0, length: s.length))
            text.replaceCharacters(in: r, with: s)
        }
        let a = attrs as? [NSAttributedString.DocumentAttributeKey: Any] ?? [:]
        var paper = (a[.paperSize] as? NSValue)?.sizeValue ?? NSSize(width: 595.28, height: 841.89)   // A4
        if paper.width < 100 || paper.height < 100 { paper = NSSize(width: 595.28, height: 841.89) }
        func m(_ k: NSAttributedString.DocumentAttributeKey) -> CGFloat {
            let v = (a[k] as? NSNumber).map { CGFloat($0.doubleValue) } ?? 72
            return v > 0 && v < paper.width / 3 ? v : 72
        }
        let (l, r, t, b) = (m(.leftMargin), m(.rightMargin), m(.topMargin), m(.bottomMargin))
        let area = NSSize(width: paper.width - l - r, height: paper.height - t - b)
        // ảnh to hơn khổ giấy thì thu nhỏ cho vừa
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { v, _, _ in
            guard let a = v as? NSTextAttachment, a.bounds.width > 0 else { return }
            let k = min(1, area.width / a.bounds.width, (area.height - 20) / a.bounds.height)
            if k < 1 { a.bounds = CGRect(x: 0, y: 0, width: a.bounds.width * k, height: a.bounds.height * k) }
        }

        let out = outURL(src, ext: "pdf")
        var box = CGRect(origin: .zero, size: paper)
        guard let ctx = CGContext(out as CFURL, mediaBox: &box,
                                  [kCGPDFContextTitle as String: src.deletingPathExtension().lastPathComponent] as CFDictionary)
        else { throw Fail("không tạo được file PDF") }

        // ngắt trang cứng trong Word (\f) → sang trang mới
        let parts = text.string.components(separatedBy: "\u{0C}")
        var loc = 0
        for part in parts {
            let len = (part as NSString).length
            let piece = text.attributedSubstring(from: NSRange(location: loc, length: len))
            loc += len + 1
            let storage = NSTextStorage(attributedString: piece.length > 0 ? piece : NSAttributedString(string: " "))
            let lm = NSLayoutManager()
            storage.addLayoutManager(lm)
            var pages = 0
            while true {
                let tc = NSTextContainer(size: area)
                tc.lineFragmentPadding = 0
                lm.addTextContainer(tc)
                let range = lm.glyphRange(for: tc)
                if range.length == 0 && pages > 0 { break }
                ctx.beginPDFPage(nil)
                ctx.saveGState()
                ctx.translateBy(x: 0, y: paper.height)
                ctx.scaleBy(x: 1, y: -1)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
                let origin = NSPoint(x: l, y: t)
                lm.drawBackground(forGlyphRange: range, at: origin)
                lm.drawGlyphs(forGlyphRange: range, at: origin)
                NSGraphicsContext.restoreGraphicsState()
                ctx.restoreGState()
                ctx.endPDFPage()
                pages += 1
                if NSMaxRange(range) >= lm.numberOfGlyphs || pages > 2000 { break }
            }
        }
        ctx.closePDF()
        return out
    }

    /// Tách ảnh khỏi .docx: trả về bản sao đã thay mỗi ảnh bằng [[CSIMGn]] và danh sách ảnh (kích thước theo point)
    private static func extractImages(_ src: URL) throws -> (dir: URL, docx: URL, images: [(Int, (image: NSImage, size: CGSize))]) {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("docx-" + UUID().uuidString)
        let x = dir.appendingPathComponent("x")
        try fm.createDirectory(at: x, withIntermediateDirectories: true)
        func sh(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: args[0]); p.arguments = Array(args.dropFirst())
            p.currentDirectoryURL = x; p.standardOutput = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            if p.terminationStatus != 0 { throw Fail("\(args[0]) lỗi") }
        }
        try sh(["/usr/bin/unzip", "-q", src.path, "-d", x.path])
        let docURL = x.appendingPathComponent("word/document.xml")
        var xml = try String(contentsOf: docURL, encoding: .utf8)
        let rels = (try? String(contentsOf: x.appendingPathComponent("word/_rels/document.xml.rels"), encoding: .utf8)) ?? ""
        var targets: [String: String] = [:]
        let relRe = try NSRegularExpression(pattern: "<Relationship [^>]*?Id=\"([^\"]+)\"[^>]*?Target=\"([^\"]+)\"")
        for m in relRe.matches(in: rels, range: NSRange(rels.startIndex..., in: rels)) {
            if let a = Range(m.range(at: 1), in: rels), let b = Range(m.range(at: 2), in: rels) { targets[String(rels[a])] = String(rels[b]) }
        }
        let dRe = try NSRegularExpression(pattern: "<w:drawing>.*?</w:drawing>", options: [.dotMatchesLineSeparators])
        let embedRe = try NSRegularExpression(pattern: "r:embed=\"([^\"]+)\"")
        let extRe = try NSRegularExpression(pattern: "<wp:extent cx=\"(\\d+)\" cy=\"(\\d+)\"")
        var images: [(Int, (image: NSImage, size: CGSize))] = []
        let ns = xml as NSString
        var out = ""
        var last = 0
        for m in dRe.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
            let frag = ns.substring(with: m.range)
            let fr = NSRange(location: 0, length: (frag as NSString).length)
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            last = NSMaxRange(m.range)
            guard let em = embedRe.firstMatch(in: frag, range: fr), let target = targets[(frag as NSString).substring(with: em.range(at: 1))],
                  let img = NSImage(contentsOf: x.appendingPathComponent("word").appendingPathComponent(target)) else {
                out += frag; continue
            }
            var size = img.size
            if let e = extRe.firstMatch(in: frag, range: fr),
               let cx = Double((frag as NSString).substring(with: e.range(at: 1))), let cy = Double((frag as NSString).substring(with: e.range(at: 2))) {
                size = CGSize(width: cx / 12700, height: cy / 12700)
            }
            let n = images.count + 1
            images.append((n, (img, size)))
            out += "<w:t>\(marker(n))</w:t>"
        }
        out += ns.substring(from: last)
        xml = out
        guard !images.isEmpty else { throw Fail("không có ảnh") }
        try xml.write(to: docURL, atomically: true, encoding: .utf8)
        let docx = dir.appendingPathComponent("tam.docx")
        try sh(["/usr/bin/zip", "-q", "-X", "-r", docx.path, "."])
        return (dir, docx, images)
    }

    // MARK: - PDF → Word

    struct Line { var text: NSAttributedString; var rect: CGRect; var size: CGFloat }

    static func pdfToWord(_ src: URL) throws -> URL {
        guard let doc = PDFDocument(url: src) else { throw Fail("không đọc được PDF") }
        if doc.isLocked { throw Fail("PDF có mật khẩu") }
        let out = NSMutableAttributedString()
        var pics: [Pic] = []
        for i in 0..<doc.pageCount {
            guard let page = doc.page(at: i) else { continue }
            if i > 0 { out.append(NSAttributedString(string: "\u{0C}")) }     // sang trang như PDF
            out.append(convert(page, &pics))
        }
        let range = NSRange(location: 0, length: out.length)
        let size = doc.page(at: 0)?.bounds(for: .cropBox).size ?? NSSize(width: 595.28, height: 841.89)
        let data = try out.data(from: range, documentAttributes: [
            .documentType: NSAttributedString.DocumentType.officeOpenXML,
            .paperSize: NSValue(size: size),
            .leftMargin: 56, .rightMargin: 56, .topMargin: 56, .bottomMargin: 56,
        ])
        let u = outURL(src, ext: "docx")
        try data.write(to: u)
        if !pics.isEmpty {
            do { try injectImages(u, pics) } catch {
                // không chèn được ảnh: ghi lại bản chỉ có chữ, bỏ chữ giữ chỗ
                appLog("chèn ảnh vào docx lỗi: \(error)")
                for p in pics {
                    let r = (out.string as NSString).range(of: marker(p.n) + "\n")
                    if r.location != NSNotFound { out.deleteCharacters(in: r) }
                }
                try out.data(from: NSRange(location: 0, length: out.length), documentAttributes: [
                    .documentType: NSAttributedString.DocumentType.officeOpenXML, .paperSize: NSValue(size: size),
                ]).write(to: u)
            }
        }
        return u
    }

    /// Ảnh chờ chèn: bộ ghi .docx của macOS bỏ qua ảnh, nên đặt chữ giữ chỗ rồi tự thay bằng ảnh trong file Word
    struct Pic { let n: Int; let png: Data; let size: CGSize }
    static func marker(_ n: Int) -> String { "[[CSIMG\(n)]]" }

    private static func injectImages(_ docx: URL, _ pics: [Pic]) throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("docx-" + UUID().uuidString)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }
        func sh(_ args: [String]) throws {
            let p = Process()
            p.executableURL = URL(fileURLWithPath: args[0])
            p.arguments = Array(args.dropFirst())
            p.currentDirectoryURL = tmp
            p.standardOutput = FileHandle.nullDevice
            try p.run(); p.waitUntilExit()
            if p.terminationStatus != 0 { throw Fail("\(args[0]) lỗi \(p.terminationStatus)") }
        }
        try sh(["/usr/bin/unzip", "-q", docx.path, "-d", tmp.path])
        let docURL = tmp.appendingPathComponent("word/document.xml")
        let relURL = tmp.appendingPathComponent("word/_rels/document.xml.rels")
        let ctURL = tmp.appendingPathComponent("[Content_Types].xml")
        var xml = try String(contentsOf: docURL, encoding: .utf8)
        var rels = try String(contentsOf: relURL, encoding: .utf8)
        var ct = try String(contentsOf: ctURL, encoding: .utf8)
        try fm.createDirectory(at: tmp.appendingPathComponent("word/media"), withIntermediateDirectories: true)
        for p in pics {
            try p.png.write(to: tmp.appendingPathComponent("word/media/csimg\(p.n).png"))
            let cx = Int(p.size.width * 12700), cy = Int(p.size.height * 12700)
            let id = 9000 + p.n
            let run = "<w:r><w:drawing><wp:inline distT=\"0\" distB=\"0\" distL=\"0\" distR=\"0\"><wp:extent cx=\"\(cx)\" cy=\"\(cy)\"/><wp:docPr id=\"\(id)\" name=\"Ảnh \(p.n)\"/><a:graphic xmlns:a=\"http://schemas.openxmlformats.org/drawingml/2006/main\"><a:graphicData uri=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:pic xmlns:pic=\"http://schemas.openxmlformats.org/drawingml/2006/picture\"><pic:nvPicPr><pic:cNvPr id=\"\(id)\" name=\"csimg\(p.n).png\"/><pic:cNvPicPr/></pic:nvPicPr><pic:blipFill><a:blip r:embed=\"rIdCs\(p.n)\"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill><pic:spPr><a:xfrm><a:off x=\"0\" y=\"0\"/><a:ext cx=\"\(cx)\" cy=\"\(cy)\"/></a:xfrm><a:prstGeom prst=\"rect\"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic></wp:inline></w:drawing></w:r>"
            let m = NSRegularExpression.escapedPattern(for: marker(p.n))
            let re = try NSRegularExpression(pattern: "<w:r>(?:(?!</w:r>).)*?" + m + "(?:(?!</w:r>).)*?</w:r>", options: [.dotMatchesLineSeparators])
            xml = re.stringByReplacingMatches(in: xml, range: NSRange(xml.startIndex..., in: xml),
                                              withTemplate: NSRegularExpression.escapedTemplate(for: run))
            rels = rels.replacingOccurrences(of: "</Relationships>", with:
                "<Relationship Id=\"rIdCs\(p.n)\" Type=\"http://schemas.openxmlformats.org/officeDocument/2006/relationships/image\" Target=\"media/csimg\(p.n).png\"/></Relationships>")
        }
        if !ct.contains("Extension=\"png\"") {
            ct = ct.replacingOccurrences(of: "<Default Extension=\"xml\"", with: "<Default Extension=\"png\" ContentType=\"image/png\"/><Default Extension=\"xml\"")
        }
        try xml.write(to: docURL, atomically: true, encoding: .utf8)
        try rels.write(to: relURL, atomically: true, encoding: .utf8)
        try ct.write(to: ctURL, atomically: true, encoding: .utf8)
        let newZip = tmp.appendingPathComponent("out.docx")
        try sh(["/usr/bin/zip", "-q", "-X", "-r", newZip.path, ".", "-x", "out.docx"])
        _ = try fm.replaceItemAt(docx, withItemAt: newZip)
    }

    private static func convert(_ page: PDFPage, _ pics: inout [Pic]) -> NSAttributedString {
        let pb = page.bounds(for: .cropBox)
        var lines: [Line] = []
        for sel in page.selection(for: pb)?.selectionsByLine() ?? [] {
            guard let a = sel.attributedString else { continue }
            let t = a.string.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { continue }
            let r = (a.string as NSString).range(of: t)
            let s = a.attributedSubstring(from: r)
            var size: CGFloat = 0
            s.enumerateAttribute(.font, in: NSRange(location: 0, length: s.length)) { v, _, _ in
                size = max(size, (v as? NSFont)?.pointSize ?? 0)
            }
            let rect = sel.bounds(for: page)
            lines.append(Line(text: s, rect: rect, size: size > 0 ? size : rect.height * 0.8))
        }
        let ocr = lines.isEmpty
        if ocr { lines = recognize(page) }                    // trang scan: quét chữ

        // khối (đoạn văn hoặc ảnh) xếp theo chiều dọc
        var blocks: [(top: CGFloat, text: NSAttributedString)] = paragraphs(lines).map { ($0.top, $0.text) }
        let textW = max(100, (lines.map(\.rect.maxX).max() ?? pb.maxX - 56) - (lines.map(\.rect.minX).min() ?? pb.minX + 56))
        for (rect, img) in images(in: page) {
            if ocr && rect.width * rect.height > pb.width * pb.height * 0.6 { continue }   // ảnh scan cả trang
            if rect.width < 12 || rect.height < 12 { continue }
            let scale = min(1, max(textW, pb.width - 112) / rect.width)
            guard let tiff = img.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { continue }
            let n = pics.count + 1
            pics.append(Pic(n: n, png: png, size: CGSize(width: rect.width * scale, height: rect.height * scale)))
            let s = NSMutableAttributedString(string: marker(n) + "\n", attributes: [.font: NSFont.systemFont(ofSize: 10)])
            let ps = NSMutableParagraphStyle(); ps.paragraphSpacingBefore = 6
            let pageMid = pb.midX
            if abs(rect.midX - pageMid) < pb.width * 0.06 { ps.alignment = .center }
            else if rect.minX > pageMid { ps.alignment = .right }
            else { ps.alignment = .left; ps.firstLineHeadIndent = max(0, rect.minX - (lines.map(\.rect.minX).min() ?? rect.minX)) }
            s.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: s.length))
            blocks.append((rect.maxY, s))
        }
        blocks.sort { $0.top > $1.top }   // PDF: y lớn = phía trên
        let res = NSMutableAttributedString()
        blocks.forEach { res.append($0.text) }
        if res.length > 0, res.string.hasSuffix("\n") { res.deleteCharacters(in: NSRange(location: res.length - 1, length: 1)) }
        return res
    }

    /// Ghép các dòng thành đoạn và đoán căn lề
    private static func paragraphs(_ lines: [Line]) -> [(top: CGFloat, text: NSAttributedString)] {
        guard !lines.isEmpty else { return [] }
        let left = lines.map(\.rect.minX).min()!, right = lines.map(\.rect.maxX).max()!
        let width = max(1, right - left), mid = (left + right) / 2
        var groups: [[Line]] = []
        for l in lines {
            if let p = groups.last?.last {
                let gap = p.rect.minY - l.rect.maxY
                let newPara = gap > p.size * 0.75                       // cách dòng rộng
                    || gap < -p.size                                     // nhảy lên trên (cột mới)
                    || abs(l.size - p.size) > 1.2                        // đổi cỡ chữ (tiêu đề)
                    || p.rect.maxX < right - width * 0.18                // dòng trước kết thúc sớm
                    || l.rect.minX > p.rect.minX + max(14, p.size)       // thụt đầu dòng
                if !newPara { groups[groups.count - 1].append(l); continue }
            }
            groups.append([l])
        }
        var res: [(CGFloat, NSAttributedString)] = []
        var prevBottom: CGFloat?
        for g in groups {
            let s = NSMutableAttributedString()
            for (i, l) in g.enumerated() {
                if i > 0 {
                    let prev = s.string
                    if !(prev.hasSuffix("-") || prev.hasSuffix("‐")) { s.append(NSAttributedString(string: " ", attributes: l.text.attributes(at: 0, effectiveRange: nil))) }
                }
                s.append(l.text)
            }
            s.append(NSAttributedString(string: "\n", attributes: g.last!.text.attributes(at: g.last!.text.length - 1, effectiveRange: nil)))

            let ps = NSMutableParagraphStyle()
            let centered = g.allSatisfy { abs($0.rect.midX - mid) < width * 0.04 && $0.rect.minX > left + width * 0.06 }
            let rightAl = !centered && g.allSatisfy { right - $0.rect.maxX < width * 0.02 && $0.rect.minX > left + width * 0.25 }
            let full = g.count > 1 && g.dropLast().allSatisfy { right - $0.rect.maxX < width * 0.03 }
            ps.alignment = centered ? .center : rightAl ? .right : full ? .justified : .left
            if ps.alignment == .left || ps.alignment == .justified {
                ps.firstLineHeadIndent = max(0, g[0].rect.minX - left)
                ps.headIndent = max(0, (g.count > 1 ? g[1] : g[0]).rect.minX - left)
            }
            let lineH = g.count > 1 ? (g[0].rect.minY - g[1].rect.minY) : g[0].size * 1.2
            if lineH > g[0].size * 0.9 && lineH < g[0].size * 3 { ps.lineHeightMultiple = min(2.5, max(1, lineH / (g[0].size * 1.2))) }
            if let pb = prevBottom { ps.paragraphSpacingBefore = min(48, max(0, pb - g[0].rect.maxY - g[0].size * 0.3)) }
            prevBottom = g.last!.rect.minY
            s.addAttribute(.paragraphStyle, value: ps, range: NSRange(location: 0, length: s.length))
            res.append((g[0].rect.maxY, s))
        }
        return res
    }

    /// Quét chữ trên trang scan (tiếng Việt + Anh)
    private static func recognize(_ page: PDFPage) -> [Line] {
        let pb = page.bounds(for: .cropBox)
        let scale: CGFloat = 2.5
        let img = page.thumbnail(of: NSSize(width: pb.width * scale, height: pb.height * scale), for: .cropBox)
        guard let cg = img.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return [] }
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["vi-VN", "en-US"]
        try? VNImageRequestHandler(cgImage: cg).perform([req])
        let obs = (req.results ?? []).sorted { $0.boundingBox.maxY > $1.boundingBox.maxY }
        return obs.compactMap { o in
            guard let t = o.topCandidates(1).first?.string else { return nil }
            let b = o.boundingBox
            let r = CGRect(x: pb.minX + b.minX * pb.width, y: pb.minY + b.minY * pb.height,
                           width: b.width * pb.width, height: b.height * pb.height)
            let size = max(6, (r.height * 0.78).rounded())
            return Line(text: NSAttributedString(string: t, attributes: [.font: NSFont(name: "Times New Roman", size: size) ?? .systemFont(ofSize: size)]),
                        rect: r, size: size)
        }
    }

    // MARK: Ảnh trong trang PDF (đọc lệnh vẽ để biết vị trí)

    private final class Scan {
        var ctm: [CGAffineTransform] = [.identity]
        var xobjects: CGPDFDictionaryRef?
        var found: [(CGRect, NSImage)] = []
        var table: CGPDFOperatorTableRef?
        var depth = 0
    }

    static func images(in page: PDFPage) -> [(CGRect, NSImage)] {
        guard let ref = page.pageRef, let pageDict = ref.dictionary else { return [] }
        let scan = Scan()
        var res: CGPDFDictionaryRef?, xo: CGPDFDictionaryRef?
        if CGPDFDictionaryGetDictionary(pageDict, "Resources", &res), let res, CGPDFDictionaryGetDictionary(res, "XObject", &xo) {
            scan.xobjects = xo
        }
        guard scan.xobjects != nil, let table = CGPDFOperatorTableCreate() else { return [] }
        defer { scan.table = nil }
        CGPDFOperatorTableSetCallback(table, "q") { _, info in
            let s = Unmanaged<Scan>.fromOpaque(info!).takeUnretainedValue(); s.ctm.append(s.ctm.last!)
        }
        CGPDFOperatorTableSetCallback(table, "Q") { _, info in
            let s = Unmanaged<Scan>.fromOpaque(info!).takeUnretainedValue(); if s.ctm.count > 1 { s.ctm.removeLast() }
        }
        CGPDFOperatorTableSetCallback(table, "cm") { scanner, info in
            let s = Unmanaged<Scan>.fromOpaque(info!).takeUnretainedValue()
            var v = [CGPDFReal](repeating: 0, count: 6)
            for i in (0..<6).reversed() { guard CGPDFScannerPopNumber(scanner, &v[i]) else { return } }
            let t = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5])
            s.ctm[s.ctm.count - 1] = t.concatenating(s.ctm.last!)
        }
        CGPDFOperatorTableSetCallback(table, "Do") { scanner, info in
            let s = Unmanaged<Scan>.fromOpaque(info!).takeUnretainedValue()
            var name: UnsafePointer<CChar>?
            guard CGPDFScannerPopName(scanner, &name), let name, let xo = s.xobjects else { return }
            var stream: CGPDFStreamRef?
            guard CGPDFDictionaryGetStream(xo, name, &stream), let stream, let d = CGPDFStreamGetDictionary(stream) else { return }
            var sub: UnsafePointer<CChar>?
            guard CGPDFDictionaryGetName(d, "Subtype", &sub), let sub else { return }
            if String(cString: sub) == "Form" {
                // khối vẽ con (ảnh hay nằm trong này): đọc tiếp bên trong, áp ma trận của khối
                guard s.depth < 6, let table = s.table else { return }
                var m = s.ctm.last!
                var arr: CGPDFArrayRef?
                if CGPDFDictionaryGetArray(d, "Matrix", &arr), let arr, CGPDFArrayGetCount(arr) == 6 {
                    var v = [CGPDFReal](repeating: 0, count: 6)
                    for i in 0..<6 { _ = CGPDFArrayGetNumber(arr, i, &v[i]) }
                    m = CGAffineTransform(a: v[0], b: v[1], c: v[2], d: v[3], tx: v[4], ty: v[5]).concatenating(m)
                }
                var res: CGPDFDictionaryRef?, sx: CGPDFDictionaryRef?
                _ = CGPDFDictionaryGetDictionary(d, "Resources", &res)
                if let res { _ = CGPDFDictionaryGetDictionary(res, "XObject", &sx) }
                let saved = (s.xobjects, s.ctm)
                s.xobjects = sx ?? s.xobjects
                s.ctm = [m]
                s.depth += 1
                let cs = CGPDFContentStreamCreateWithStream(stream, res ?? d, CGPDFScannerGetContentStream(scanner))
                let sc = CGPDFScannerCreate(cs, table, info)
                CGPDFScannerScan(sc)
                CGPDFScannerRelease(sc)
                CGPDFContentStreamRelease(cs)
                s.depth -= 1
                (s.xobjects, s.ctm) = saved
                return
            }
            guard let img = DocConvert.decode(stream) else { return }
            let r = CGRect(x: 0, y: 0, width: 1, height: 1).applying(s.ctm.last!)
            s.found.append((r, img))
        }
        scan.table = table
        let cs = CGPDFContentStreamCreateWithPage(ref)
        let scanner = CGPDFScannerCreate(cs, table, Unmanaged.passUnretained(scan).toOpaque())
        CGPDFScannerScan(scanner)
        CGPDFScannerRelease(scanner)
        CGPDFContentStreamRelease(cs)
        CGPDFOperatorTableRelease(table)
        return scan.found
    }

    fileprivate static func decode(_ stream: CGPDFStreamRef) -> NSImage? {
        guard let d = CGPDFStreamGetDictionary(stream) else { return nil }
        var sub: UnsafePointer<CChar>?
        guard CGPDFDictionaryGetName(d, "Subtype", &sub), let sub, String(cString: sub) == "Image" else { return nil }
        var fmt = CGPDFDataFormat.raw
        guard let data = CGPDFStreamCopyData(stream, &fmt) as Data? else { return nil }
        if fmt != .raw { return NSImage(data: data) }        // JPEG / JPEG2000: dùng thẳng
        var w: CGPDFInteger = 0, h: CGPDFInteger = 0, bpc: CGPDFInteger = 8
        guard CGPDFDictionaryGetInteger(d, "Width", &w), CGPDFDictionaryGetInteger(d, "Height", &h) else { return nil }
        _ = CGPDFDictionaryGetInteger(d, "BitsPerComponent", &bpc)
        var comps = 3
        var csName: UnsafePointer<CChar>?
        var csArr: CGPDFArrayRef?
        if CGPDFDictionaryGetName(d, "ColorSpace", &csName), let csName {
            switch String(cString: csName) {
            case "DeviceGray": comps = 1
            case "DeviceRGB": comps = 3
            case "DeviceCMYK": comps = 4
            default: return nil
            }
        } else if CGPDFDictionaryGetArray(d, "ColorSpace", &csArr), let csArr {
            var first: UnsafePointer<CChar>?, icc: CGPDFStreamRef?
            guard CGPDFArrayGetName(csArr, 0, &first), let first, String(cString: first) == "ICCBased",
                  CGPDFArrayGetStream(csArr, 1, &icc), let icc, let id = CGPDFStreamGetDictionary(icc) else { return nil }
            var n: CGPDFInteger = 3
            _ = CGPDFDictionaryGetInteger(id, "N", &n)
            comps = n
        } else { return nil }
        guard bpc == 8, data.count >= w * h * comps else { return nil }
        let space: CGColorSpace = comps == 1 ? CGColorSpaceCreateDeviceGray() : comps == 4 ? CGColorSpaceCreateDeviceCMYK() : CGColorSpaceCreateDeviceRGB()
        guard let prov = CGDataProvider(data: data as CFData),
              let cg = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 8 * comps, bytesPerRow: w * comps,
                               space: space, bitmapInfo: CGBitmapInfo(rawValue: 0), provider: prov, decode: nil,
                               shouldInterpolate: true, intent: .defaultIntent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: w, height: h))
    }
}
