// Quét chữ trên màn hình: ⇧⌘R → kéo chọn vùng → cửa sổ hiện chữ để bôi đen và ⌘C
// Dùng bộ nhận dạng Vision có sẵn của macOS, chạy hoàn toàn trên máy.

import AppKit
import Vision

enum OCR {
    /// Nhận diện chữ và ghép lại theo dòng: trên xuống dưới, trái sang phải
    static func recognize(_ cg: CGImage) -> String {
        let req = VNRecognizeTextRequest()
        req.recognitionLevel = .accurate
        req.usesLanguageCorrection = true
        req.recognitionLanguages = ["vi-VT", "en-US"]
        try? VNImageRequestHandler(cgImage: cg).perform([req])

        let pieces = (req.results ?? [])
            .compactMap { o -> (box: CGRect, text: String)? in
                guard let s = o.topCandidates(1).first?.string else { return nil }
                return (o.boundingBox, s)
            }
            .sorted { $0.box.midY > $1.box.midY }   // toạ độ Vision: gốc ở dưới

        var lines: [[(box: CGRect, text: String)]] = []
        for p in pieces {
            if let ref = lines.last?.first,
               abs(ref.box.midY - p.box.midY) < min(ref.box.height, p.box.height) * 0.5 {
                lines[lines.count - 1].append(p)
            } else {
                lines.append([p])
            }
        }
        return lines
            .map { $0.sorted { $0.box.minX < $1.box.minX }.map(\.text).joined(separator: "  ") }
            .joined(separator: "\n")
    }
}

final class OCRController: NSObject {
    private var window: NSWindow?
    private var textView: NSTextView!
    private var infoLabel: NSTextField!
    private var escMonitor: Any?
    private var busy = false
    private var prevApp: NSRunningApplication?

    /// Gửi chữ sang cửa sổ dịch (gắn từ AppDelegate)
    static var onTranslate: ((String) -> Void)?

    func start() {
        captureRegion { [weak self] cg in
            let text = OCR.recognize(cg)
            DispatchQueue.main.async { self?.show(text) }
        }
    }

    /// Cho người dùng kéo chọn một vùng màn hình, trả về ảnh vùng đó (dùng chung cho quét chữ và quét QR)
    func captureRegion(_ done: @escaping (CGImage) -> Void) {
        guard !busy else { return }
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier { prevApp = front }
        guard CGPreflightScreenCaptureAccess() else {
            // Chưa có quyền thì macOS chặn chụp → báo rõ cho người dùng thay vì im lặng
            CGRequestScreenCaptureAccess()   // thêm ClipStack vào danh sách Ghi màn hình
            appLog("ocr: chưa có quyền Ghi màn hình")
            askPermission()
            return
        }
        busy = true
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("clipstack-ocr-\(UUID().uuidString).png")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        p.arguments = ["-i", "-x", tmp.path]   // -i: kéo chọn vùng (Space để chọn cửa sổ), -x: không kêu
        p.terminationHandler = { [weak self] proc in
            defer { try? FileManager.default.removeItem(at: tmp) }
            appLog("capture: exit=\(proc.terminationStatus) file=\(FileManager.default.fileExists(atPath: tmp.path))")
            let cg = NSImage(contentsOf: tmp)?.cgImage(forProposedRect: nil, context: nil, hints: nil)
            DispatchQueue.main.async { self?.busy = false }
            if let cg { done(cg) }   // bấm Esc huỷ chọn vùng thì không có ảnh
        }
        do { try p.run() } catch { busy = false }
    }

    private func askPermission() {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Cần quyền Ghi màn hình để quét màn hình"
        a.informativeText = """
        1. Bấm "Mở Cài đặt", bật công tắc cạnh ClipStack trong mục Bản ghi âm thanh hệ thống & màn hình.
        2. Quay lại đây bấm "Khởi động lại ClipStack" (macOS chỉ áp dụng quyền sau khi mở lại app).
        3. Bấm \(Shortcuts.label("ocr")) để quét.
        """
        a.addButton(withTitle: "Mở Cài đặt")
        a.addButton(withTitle: "Khởi động lại ClipStack")
        a.addButton(withTitle: "Để sau")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            let url = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"
            if let u = URL(string: url) { NSWorkspace.shared.open(u) }
        case .alertSecondButtonReturn:
            Self.relaunch()
        default: break
        }
    }

    static func relaunch() {
        let path = Bundle.main.bundlePath
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", path]
        try? p.run()
        NSApp.terminate(nil)
    }

    private func show(_ text: String) {
        if window == nil { buildWindow() }
        guard let w = window else { return }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        textView.string = trimmed
        if trimmed.isEmpty {
            infoLabel.stringValue = CGPreflightScreenCaptureAccess()
                ? "Không tìm thấy chữ trong vùng đã chọn."
                : "Chưa có quyền Ghi màn hình: Cài đặt → Quyền riêng tư & Bảo mật → Ghi màn hình, bật ClipStack rồi thử lại."
        } else {
            let n = trimmed.split(separator: "\n").count
            infoLabel.stringValue = "\(n) dòng · bôi đen rồi ⌘C để chép · esc để đóng"
        }

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let vf = screen?.visibleFrame {
            let s = w.frame.size
            w.setFrameOrigin(NSPoint(x: vf.midX - s.width / 2, y: vf.midY - s.height / 2))
        }
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
        w.makeFirstResponder(textView)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
    }

    @objc private func translateAll() {
        let sel = textView.selectedRange()
        let text = sel.length > 0 ? (textView.string as NSString).substring(with: sel) : textView.string
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        window?.orderOut(nil)
        Self.onTranslate?(text)
    }

    @objc private func copyAll() {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(textView.string, forType: .string)
        infoLabel.stringValue = "Đã chép tất cả ✓"
    }

    private func buildWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 540, height: 360),
                         styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Chữ nhận diện được"
        w.titlebarAppearsTransparent = true
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.minSize = NSSize(width: 320, height: 200)
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]

        let bg = NSVisualEffectView()
        bg.material = .popover
        bg.blendingMode = .behindWindow
        bg.state = .active
        w.contentView = bg

        let scroll = NSTextView.scrollableTextView()
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        textView = (scroll.documentView as! NSTextView)
        textView.isEditable = true          // sửa được nếu nhận diện sai vài chữ
        textView.isRichText = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 14)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false

        infoLabel = NSTextField(labelWithString: "")
        infoLabel.font = .systemFont(ofSize: 11)
        infoLabel.textColor = .secondaryLabelColor
        infoLabel.lineBreakMode = .byTruncatingTail
        infoLabel.translatesAutoresizingMaskIntoConstraints = false

        let trBtn = NSButton(title: "Dịch", target: self, action: #selector(translateAll))
        trBtn.bezelStyle = .rounded
        trBtn.controlSize = .small
        trBtn.translatesAutoresizingMaskIntoConstraints = false
        let copyBtn = NSButton(title: "Chép tất cả", target: self, action: #selector(copyAll))
        copyBtn.bezelStyle = .rounded
        copyBtn.controlSize = .small
        copyBtn.translatesAutoresizingMaskIntoConstraints = false

        bg.addSubview(scroll)
        bg.addSubview(infoLabel)
        bg.addSubview(copyBtn)
        bg.addSubview(trBtn)
        NSLayoutConstraint.activate([
            trBtn.trailingAnchor.constraint(equalTo: copyBtn.leadingAnchor, constant: -6),
            trBtn.centerYAnchor.constraint(equalTo: copyBtn.centerYAnchor),
            scroll.topAnchor.constraint(equalTo: bg.topAnchor, constant: 30),
            scroll.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: copyBtn.topAnchor, constant: -8),
            copyBtn.trailingAnchor.constraint(equalTo: bg.trailingAnchor, constant: -12),
            copyBtn.bottomAnchor.constraint(equalTo: bg.bottomAnchor, constant: -10),
            infoLabel.leadingAnchor.constraint(equalTo: bg.leadingAnchor, constant: 14),
            infoLabel.centerYAnchor.constraint(equalTo: copyBtn.centerYAnchor),
            infoLabel.trailingAnchor.constraint(lessThanOrEqualTo: trBtn.leadingAnchor, constant: -8),
        ])

        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, let w = self.window, e.window === w, e.keyCode == 53 else { return e }
            w.orderOut(nil)
            self.prevApp?.activate()   // trả lại app đang dùng
            return nil
        }
        window = w
    }
}
