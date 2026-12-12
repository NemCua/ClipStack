// Dịch chữ đang bôi đen (⇧⌘T): Anh ↔ Việt bằng bộ dịch có sẵn của macOS, chạy trên máy.
// Kèm FloatingCard: khung nổi nền mờ dùng chung cho dịch và mã QR.

import AppKit
import SwiftUI
import Translation
import NaturalLanguage
import Carbon.HIToolbox

// MARK: - Khung nổi dùng chung

final class FloatingCard: NSObject, NSWindowDelegate {
    private let panel: CardPanel
    private var prevApp: NSRunningApplication?
    private var escMonitor: Any?
    /// Đã kéo đi / đưa ra giữa → giữ nguyên trên màn hình, bấm ra ngoài không tự tắt
    private(set) var pinned = false

    override init() {
        panel = CardPanel(contentRect: .zero, styleMask: [.borderless, .fullSizeContentView],
                         backing: .buffered, defer: false)
        super.init()
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .floating
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.delegate = self
        panel.onMoved = { [weak self] in self?.pin() }
        escMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.panel, e.keyCode == UInt16(kVK_Escape) else { return e }
            self.close(restoreFocus: true)
            return nil
        }
    }

    /// Hiện nội dung SwiftUI có kích thước cố định, gần con trỏ chuột
    /// dragAnywhere: nắm chỗ nào trên ô cũng kéo đi được (thẻ QR). Hộp dịch thì không, để còn bôi đen chữ.
    func show<V: View>(_ view: V, size: NSSize, dragAnywhere: Bool = false) {
        panel.dragAnywhere = dragAnywhere
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier { prevApp = front }
        pinned = false
        panel.level = .floating
        panel.hidesOnDeactivate = true
        let host = NSHostingController(rootView: AnyView(
            view.frame(width: size.width, height: size.height)
                .background(VisualEffect())
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.12)))
        ))
        host.sizingOptions = []
        panel.contentViewController = host

        let m = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(m, $0.frame, false) } ?? NSScreen.main
        let vf = screen?.visibleFrame ?? .zero
        var x = m.x + 12, y = m.y - size.height - 12        // dưới-phải con trỏ
        x = min(max(x, vf.minX + 8), vf.maxX - size.width - 8)
        if y < vf.minY + 8 { y = m.y + 16 }                   // sát mép dưới thì hiện phía trên
        y = min(max(y, vf.minY + 8), vf.maxY - size.height - 8)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)

        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func close(restoreFocus: Bool) {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        panel.contentViewController = nil
        if restoreFocus { prevApp?.activate() }
    }

    func windowDidResignKey(_ notification: Notification) { if !pinned { close(restoreFocus: false) } }

    /// Bay ra giữa màn hình đang chứa ô (để giơ cho mọi người xem)
    func center() {
        pin()
        let screen = panel.screen ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        let size = panel.frame.size
        let r = NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2, width: size.width, height: size.height)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.25
            ctx.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            panel.animator().setFrame(r, display: true)
        }
    }

    private func pin() {
        guard !pinned else { return }
        pinned = true
        panel.level = .statusBar        // nổi trên mọi cửa sổ khi đang trình chiếu
        panel.hidesOnDeactivate = false // bấm sang app khác vẫn còn
    }
}

/// Panel không viền, kéo được bằng chuột ở tầng cửa sổ (chắc hơn cử chỉ kéo của SwiftUI vì cửa sổ di chuyển dưới chuột)
final class CardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var dragAnywhere = false
    var onMoved: () -> Void = {}
    private var start: (mouse: NSPoint, origin: NSPoint)?
    private var moving = false

    /// Nhấn vào ô chữ (gõ / bôi đen) thì không kéo cửa sổ
    private func overText(_ e: NSEvent) -> Bool {
        guard let cv = contentView else { return false }
        var v = cv.hitTest(cv.convert(e.locationInWindow, from: nil))
        while let x = v, x !== cv {
            if x is NSTextView || x is NSScrollView || x is NSTextField { return true }
            v = x.superview
        }
        return false
    }

    override func sendEvent(_ e: NSEvent) {
        switch e.type {
        case .leftMouseDown:
            // hộp dịch: kéo ở đâu cũng được trừ ô chữ; thẻ QR: kéo ở đâu cũng được
            guard dragAnywhere || !overText(e) else { start = nil; super.sendEvent(e); return }
            start = (NSEvent.mouseLocation, frame.origin)
            moving = false
            super.sendEvent(e)
        case .leftMouseDragged:
            guard let s = start else { super.sendEvent(e); return }
            let m = NSEvent.mouseLocation
            let dx = m.x - s.mouse.x, dy = m.y - s.mouse.y
            if !moving && hypot(dx, dy) < 3 { super.sendEvent(e); return }
            moving = true
            setFrameOrigin(NSPoint(x: s.origin.x + dx, y: s.origin.y + dy))
            onMoved()
        case .leftMouseUp:
            start = nil
            if moving { moving = false; return }   // vừa kéo xong: không tính là bấm nút
            super.sendEvent(e)
        default:
            super.sendEvent(e)
        }
    }
}

// MARK: - Lấy chữ đang bôi đen

enum Selection {
    /// Lấy chữ đang bôi đen ở app bất kỳ:
    /// 1) đọc thẳng qua Trợ năng (không đụng clipboard), 2) không được thì giả lập ⌘C rồi trả clipboard như cũ
    static func grab(_ done: @escaping (String?) -> Void) {
        if let s = axSelectedText() { done(s); return }
        let pb = NSPasteboard.general
        let old = pb.string(forType: .string)
        let before = pb.changeCount
        ClipStore.ignoreUntil = Date().addingTimeInterval(2.5)
        // Đợi nhả ⇧ / ⌥ / ⌃ của phím tắt: còn giữ thì ⌘C giả lập sẽ thành ⇧⌘C… và app không chép
        afterModifiersUp {
            postCmdC()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                guard pb.changeCount != before, let s = pb.string(forType: .string),
                      !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { done(nil); return }
                if let old {
                    pb.clearContents()
                    pb.setString(old, forType: .string)
                }
                done(s)
            }
        }
    }

    /// Chữ đang bôi đen trong ô đang gõ (app chuẩn của macOS, phần lớn app khác)
    static func axSelectedText() -> String? {
        guard AXIsProcessTrusted() else { return nil }
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.3)
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(sys, kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let f = focused, CFGetTypeID(f) == AXUIElementGetTypeID() else { return nil }
        var sel: CFTypeRef?
        guard AXUIElementCopyAttributeValue(f as! AXUIElement, kAXSelectedTextAttribute as CFString, &sel) == .success,
              let s = sel as? String, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return s
    }

    private static func afterModifiersUp(_ go: @escaping () -> Void, tries: Int = 0) {
        let held = CGEventSource.flagsState(.combinedSessionState).intersection([.maskShift, .maskAlternate, .maskControl, .maskCommand])
        if held.isEmpty || tries >= 60 { go(); return }       // tối đa ~1,2 giây
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { afterModifiersUp(go, tries: tries + 1) }
    }

    /// ⌘C với nguồn riêng: không bị trộn phím đang giữ trên bàn phím
    private static func postCmdC() {
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_C), keyDown: down)
            e?.flags = .maskCommand
            e?.post(tap: .cghidEventTap)
        }
    }
}

// MARK: - Dịch

struct TranslateView: View {
    let onClose: () -> Void
    @State private var source: String
    @State private var toVietnamese: Bool
    @State private var manualDirection = false     // đã bấm đổi chiều thì không tự đoán nữa
    @State private var result = ""
    @State private var status = ""
    @State private var needsPack = false
    @State private var pending: DispatchWorkItem?
    @FocusState private var editing: Bool
    private let job = Job()

    /// Chữ đang chờ dịch (giữ ngoài @State để khối translationTask luôn đọc được bản mới nhất)
    final class Job { var text = "" }

    init(source: String, onClose: @escaping () -> Void) {
        self.onClose = onClose
        _source = State(initialValue: source)
        _toVietnamese = State(initialValue: Self.detectToVietnamese(source))
    }

    static func detectToVietnamese(_ s: String) -> Bool {
        let rec = NLLanguageRecognizer()
        rec.processString(s)
        return rec.dominantLanguage != .vietnamese
    }

    private var langs: (Locale.Language, Locale.Language) {
        let en = Locale.Language(identifier: "en"), vi = Locale.Language(identifier: "vi")
        return toVietnamese ? (en, vi) : (vi, en)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "character.bubble").font(.system(size: 12))
                Text("Dịch").font(.system(size: 12, weight: .semibold))
                Spacer()
                CircleButton(symbol: "xmark", help: "Đóng (esc)") { onClose() }
            }
            HStack(spacing: 0) {
                pane(title: toVietnamese ? "Tiếng Anh" : "Tiếng Việt") {
                    ZStack(alignment: .topLeading) {
                        if source.isEmpty {
                            Text("Gõ hoặc dán chữ cần dịch…").font(.system(size: 14)).foregroundStyle(.tertiary)
                                .padding(.leading, 5).padding(.top, 1)
                        }
                        TextEditor(text: $source)
                            .font(.system(size: 14))
                            .scrollContentBackground(.hidden)
                            .focused($editing)
                    }
                }
                Button { toVietnamese.toggle(); manualDirection = true; run(now: true) } label: {
                    Image(systemName: "arrow.left.arrow.right").font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                        .contentShape(Circle())
                }
                .buttonStyle(.plain).help("Đổi chiều dịch").padding(.horizontal, 6)
                pane(title: toVietnamese ? "Tiếng Việt" : "Tiếng Anh") {
                    if needsPack {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Máy chưa có gói dịch Anh ↔ Việt (dịch ngay trên máy, tải một lần, khoảng vài trăm MB).")
                                .font(.system(size: 12)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Tải gói dịch") { LangPack.download { run(now: true) } }
                                .controlSize(.small)
                            Button("Mở Cài đặt ngôn ngữ") { LangPack.openSettings() }
                                .controlSize(.small).buttonStyle(.link).font(.system(size: 11))
                        }
                        .padding(.horizontal, 5).padding(.top, 1)
                    } else {
                    ScrollView {
                        Text(result.isEmpty ? status : result)
                            .font(.system(size: 14))
                            .foregroundStyle(result.isEmpty ? .secondary : .primary)
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 5).padding(.top, 1)
                    }
                    }
                }
            }
            HStack {
                Text(source.isEmpty ? "Gõ bên trái, bản dịch hiện bên phải" : "\(source.count) ký tự · ⌘↩ chép bản dịch")
                    .font(.system(size: 10)).foregroundStyle(.tertiary)
                Spacer()
                Button("Chép bản dịch") { copyResult() }
                    .controlSize(.small)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(result.isEmpty)
            }
        }
        .padding(12)
        .onAppear {
            if source.isEmpty { editing = true } else { run(now: true) }
        }
        .onChange(of: source) { _, _ in run(now: false) }
    }

    private func pane<C: View>(title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title.uppercased()).font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
            content()
                .padding(6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.05)))
        }
    }

    /// Dịch lại: gõ thì đợi 0,5 giây sau lần gõ cuối, còn mở hộp / đổi chiều thì dịch ngay
    private func run(now: Bool) {
        pending?.cancel()
        let text = source
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            result = ""; status = ""; job.text = ""; return
        }
        let w = DispatchWorkItem {
            if !manualDirection { toVietnamese = Self.detectToVietnamese(text) }
            job.text = text
            status = "Đang dịch…"
            result = ""
            let (s, t) = langs
            Task { @MainActor in
                // Hỏi trước gói ngôn ngữ đã tải chưa: chưa có thì hiện nút tải thay vì đứng im
                let st = await LanguageAvailability().status(from: s, to: t)
                guard job.text == text else { return }
                guard st == .installed else {
                    needsPack = st == .supported
                    status = st == .supported ? "" : "macOS không hỗ trợ dịch cặp ngôn ngữ này"
                    return
                }
                needsPack = false
                guard #available(macOS 26, *) else { status = "Cần macOS 26 trở lên"; return }
                do {
                    let r = try await TranslationSession(installedSource: s, target: t).translate(text)
                    if job.text == text { result = r.targetText; status = "" }
                } catch {
                    if job.text == text { status = "Chưa dịch được: \(error.localizedDescription)" }
                    appLog("translate lỗi: \(error)")
                }
            }
        }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 0 : 0.5), execute: w)
    }

    private func copyResult() {
        guard !result.isEmpty else { return }
        ClipStore.ignoreUntil = .distantPast
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(result, forType: .string)
        onClose()
    }
}

/// Tải gói dịch Anh ↔ Việt. Bảng hỏi tải của macOS chỉ hiện được trong một cửa sổ thường (không hiện trong ô nổi),
/// nên mở một cửa sổ nhỏ có thanh tiêu đề rồi nhờ SwiftUI gọi prepareTranslation().
enum LangPack {
    private static var window: NSWindow?

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Localization-Settings.extension")!)
    }

    static func download(done: @escaping () -> Void) {
        window?.close()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 120),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Tải gói dịch Anh ↔ Việt"
        w.isReleasedWhenClosed = false
        w.level = .floating
        w.contentView = NSHostingView(rootView: DownloadView {
            w.close(); window = nil; done()
        })
        w.center()
        window = w
        NSApp.activate(ignoringOtherApps: true)
        w.makeKeyAndOrderFront(nil)
    }

    struct DownloadView: View {
        let finished: () -> Void
        @State private var config: TranslationSession.Configuration?
        @State private var text = "macOS sẽ hỏi bạn có muốn tải gói ngôn ngữ không, bấm Tải về nhé…"

        var body: some View {
            VStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text(text).font(.system(size: 12)).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Mở Cài đặt ngôn ngữ thay vào đó") { LangPack.openSettings() }
                    .buttonStyle(.link).font(.system(size: 11))
            }
            .padding(16).frame(width: 380, height: 120)
            .onAppear {
                config = .init(source: Locale.Language(identifier: "en"), target: Locale.Language(identifier: "vi"))
            }
            .translationTask(config) { session in
                do {
                    try await session.prepareTranslation()
                    let st = await LanguageAvailability().status(from: Locale.Language(identifier: "en"),
                                                                 to: Locale.Language(identifier: "vi"))
                    await MainActor.run {
                        if st == .installed { finished() } else { text = "Chưa tải xong. Thử lại hoặc tải trong Cài đặt." }
                    }
                } catch {
                    appLog("tải gói dịch lỗi: \(error)")
                    await MainActor.run { text = "Không tải được: \(error.localizedDescription)" }
                }
            }
        }
    }
}

final class Translator {
    private let card = FloatingCard()

    /// ⇧⌘T: có chữ bôi đen thì điền sẵn vào bên trái và dịch luôn; không có thì mở hộp trống để gõ
    func translateSelection() {
        Selection.grab { [weak self] text in self?.show(text ?? "") }
    }

    func show(_ text: String) {
        let t = String(text.prefix(5000))
        card.show(TranslateView(source: t) { [weak self] in self?.card.close(restoreFocus: true) },
                  size: NSSize(width: 640, height: 320))
    }
}
