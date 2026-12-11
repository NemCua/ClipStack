// Tiện ích Quick Look của ClipStack: nhấn phím cách trong Finder để xem trước
// - .glb / .gltf: xem 3D, xoay được
// - font web .woff / .woff2: xem mẫu chữ
// - file code / cấu hình mà macOS không nhận ra (.sql .scss .cs .dart .tscn .toml …): xem dạng chữ
// - .fbx: xem 3D
// - video .webm / .mkv: phát bằng WebKit

import AppKit
import Quartz
import CoreText
import WebKit

@objc(PreviewViewController)
final class PreviewViewController: NSViewController, QLPreviewingController {
    override var nibName: NSNib.Name? { nil }
    private let media = MediaPreview()

    override func viewWillDisappear() {
        super.viewWillDisappear()
        media.stop()
    }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
    }

    func preparePreviewOfFile(at url: URL, completionHandler handler: @escaping (Error?) -> Void) {
        let ext = url.pathExtension.lowercased()
        let content: NSView
        switch ext {
        case "webm", "mkv":
            content = media.make(url)
            preferredContentSize = NSSize(width: 960, height: 560)
        case "glb", "gltf", "fbx":
            content = Viewer3D.makeView(for: url)
            preferredContentSize = NSSize(width: 900, height: 650)
        case "woff", "woff2", "ttf", "otf":
            content = FontPreview.make(url)
            preferredContentSize = NSSize(width: 820, height: 600)
        default:
            content = TextPreview.make(url)
            preferredContentSize = NSSize(width: 860, height: 700)
        }
        content.frame = view.bounds
        content.autoresizingMask = [.width, .height]
        view.subviews.forEach { $0.removeFromSuperview() }
        view.addSubview(content)
        handler(nil)
    }
}

enum TextPreview {
    static func make(_ url: URL) -> NSView {
        let limit = 2_000_000
        var text: String
        if let h = try? FileHandle(forReadingFrom: url) {
            let d = (try? h.read(upToCount: limit)) ?? Data()
            try? h.close()
            if d.prefix(8192).contains(0) {
                text = "(File nhị phân, không phải chữ — \(d.count) byte đầu)"
            } else {
                text = String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self)
                let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0
                if size > limit { text += "\n\n… (file dài, chỉ hiện 2 MB đầu)" }
            }
        } else {
            text = "Không đọc được file"
        }
        let scroll = NSTextView.scrollableTextView()
        let tv = scroll.documentView as! NSTextView
        tv.isEditable = false
        tv.isSelectable = true
        tv.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        tv.textContainerInset = NSSize(width: 10, height: 10)
        tv.string = text
        tv.textColor = .textColor
        tv.backgroundColor = .textBackgroundColor
        return scroll
    }
}

enum FontPreview {
    static func make(_ url: URL) -> NSView {
        guard let data = try? Data(contentsOf: url),
              let descs = CTFontManagerCreateFontDescriptorsFromData(data as CFData) as? [CTFontDescriptor],
              let d = descs.first else {
            return Viewer3D.messageView("Không đọc được font này", detail: url.lastPathComponent)
        }
        let name = CTFontDescriptorCopyAttribute(d, kCTFontDisplayNameAttribute) as? String ?? url.lastPathComponent
        let s = NSMutableAttributedString()
        func add(_ t: String, _ size: CGFloat, ui: Bool = false) {
            let f: NSFont = ui ? .systemFont(ofSize: size) : (CTFontCreateWithFontDescriptor(d, size, nil) as NSFont)
            s.append(NSAttributedString(string: t + "\n", attributes: [.font: f, .foregroundColor: NSColor.textColor]))
        }
        add(name + (descs.count > 1 ? "  (\(descs.count) kiểu)" : ""), 13, ui: true)
        add("", 8, ui: true)
        add("Aa Bb Cc", 64)
        add("Tiếng Việt: Đường phố Hà Nội mùa thu thật đẹp", 30)
        add("ABCDEFGHIJKLMNOPQRSTUVWXYZ", 24)
        add("abcdefghijklmnopqrstuvwxyz", 24)
        add("0123456789 !@#$%&*()[]{}?", 24)
        for z in [12, 16, 20] { add("\(z)pt — The quick brown fox jumps over the lazy dog. Ăn quả nhớ kẻ trồng cây.", CGFloat(z)) }
        let scroll = NSTextView.scrollableTextView()
        let tv = scroll.documentView as! NSTextView
        tv.isEditable = false
        tv.textContainerInset = NSSize(width: 16, height: 16)
        tv.textStorage?.setAttributedString(s)
        tv.backgroundColor = .textBackgroundColor
        return scroll
    }
}

// MARK: - Âm thanh / video

final class MediaPreview {
    private var web: WKWebView?
    private var schemeHandler: FileSchemeHandler?

    func make(_ url: URL) -> NSView {
        let ext = url.pathExtension.lowercased()
        // webm/mkv: WebKit phát, dữ liệu được đưa qua scheme riêng (tiến trình web không tự đọc được file)
        let cfg = WKWebViewConfiguration()
        cfg.mediaTypesRequiringUserActionForPlayback = []
        let handler = FileSchemeHandler(url: url)
        cfg.setURLSchemeHandler(handler, forURLScheme: "csmedia")
        schemeHandler = handler
        let w = WKWebView(frame: .zero, configuration: cfg)
        let html = """
        <html><body style="margin:0;background:#111;display:flex;align-items:center;justify-content:center;height:100vh">
        <video src="csmedia://file/media.\(ext)" controls autoplay style="max-width:100%;max-height:100%"></video>
        </body></html>
        """
        w.loadHTMLString(html, baseURL: URL(string: "csmedia://file/"))
        web = w
        return w
    }

    func stop() {
        web?.pauseAllMediaPlayback(completionHandler: nil)
        web?.loadHTMLString("", baseURL: nil)
        web = nil
    }
}

/// Trả dữ liệu file cho WebKit, hỗ trợ đọc từng đoạn (Range) để tua và để file lớn không phải nạp hết
final class FileSchemeHandler: NSObject, WKURLSchemeHandler {
    let url: URL
    init(url: URL) { self.url = url }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let reqURL = task.request.url, let h = try? FileHandle(forReadingFrom: url) else {
            task.didFailWithError(NSError(domain: "ClipStack", code: 1)); return
        }
        defer { try? h.close() }
        let size = Int((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).flatMap { $0 } ?? 0)
        let mime = ["webm": "video/webm", "mkv": "video/x-matroska"][url.pathExtension.lowercased()] ?? "application/octet-stream"
        var start = 0, end = size - 1, partial = false
        if let r = task.request.value(forHTTPHeaderField: "Range"), r.hasPrefix("bytes=") {
            let parts = r.dropFirst(6).split(separator: "-", omittingEmptySubsequences: false)
            if let a = parts.first.flatMap({ Int($0) }) { start = a }
            if parts.count > 1, let b = Int(parts[1]) { end = min(b, size - 1) }
            partial = true
        }
        end = min(end, start + 8 * 1024 * 1024 - 1, size - 1)   // mỗi lần tối đa 8 MB
        guard start <= end else { task.didFailWithError(NSError(domain: "ClipStack", code: 2)); return }
        try? h.seek(toOffset: UInt64(start))
        let data = (try? h.read(upToCount: end - start + 1)) ?? Data()
        var headers = ["Content-Type": mime, "Accept-Ranges": "bytes", "Content-Length": String(data.count)]
        if partial || end < size - 1 { headers["Content-Range"] = "bytes \(start)-\(start + data.count - 1)/\(size)" }
        let resp = HTTPURLResponse(url: reqURL, statusCode: (partial || end < size - 1) ? 206 : 200,
                                   httpVersion: "HTTP/1.1", headerFields: headers)!
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}
