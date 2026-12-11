// Tinh chỉnh Finder cho giống Windows:
// - Enter mở file / vào thư mục (macOS mặc định Enter = đổi tên). Đang gõ chữ (đổi tên, ô tìm kiếm, hộp thoại) thì Enter vẫn như cũ.
// - Dừng chuột trên file / thư mục ~0,1 giây (hoặc bấm 1 lần vào nó) → hiện ô thông tin nhỏ: dung lượng, số mục, kích thước ảnh, thời lượng video, ngày sửa.
// Chỉ hoạt động khi Finder đang ở phía trước; app khác ở trước thì không theo dõi gì.

import AppKit
import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

private func axf(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}

final class FinderTweaks {
    static let shared = FinderTweaks()

    var enterOpens: Bool {
        get { UserDefaults.standard.object(forKey: "finderEnterOpen") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "finderEnterOpen"); refresh() }
    }
    var hoverInfo: Bool {
        get { UserDefaults.standard.object(forKey: "finderHoverInfo") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "finderHoverInfo"); refresh() }
    }

    private var finderPid: pid_t = 0
    private var finderFront = false
    private var activateObs: Any?
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var converting = false
    private var moveMonitor: Any?
    private var hoverWork: DispatchWorkItem?
    private let tip = HoverTip()

    func start() {
        guard AXIsProcessTrusted() else { return }
        if activateObs == nil {
            activateObs = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in self?.refresh() }
        }
        refresh()
    }

    /// Bật/tắt theo dõi tùy Finder có đang ở trước không
    private func refresh() {
        let front = NSWorkspace.shared.frontmostApplication
        finderFront = front?.bundleIdentifier == "com.apple.finder"
        if finderFront, let p = front?.processIdentifier { finderPid = p }

        if enterOpens && finderFront { startTap() } else { stopTap() }
        if hoverInfo && finderFront {
            if moveMonitor == nil {
                moveMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .scrollWheel, .leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] e in
                    self?.mouseEvent(e)
                }
            }
        } else {
            if let m = moveMonitor { NSEvent.removeMonitor(m); moveMonitor = nil }
            hoverWork?.cancel()
            tip.hide()
        }
    }

    // MARK: Enter để mở

    private func startTap() {
        guard tap == nil else { return }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<FinderTweaks>.fromOpaque(refcon).takeUnretainedValue().handleKey(type, event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: cb,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return }
        tap = t
        tapSource = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), tapSource, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
    }

    private func stopTap() {
        if let s = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        tap = nil; tapSource = nil; converting = false
    }

    private func handleKey(_ type: CGEventType, _ e: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(e)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return pass
        }
        let key = e.getIntegerValueField(.keyboardEventKeycode)
        guard key == 36 || key == 76 else { return pass }                  // ↩ / Enter bàn phím số
        if type == .keyUp {
            if converting { converting = false; return nil }   // đã thay bằng lệnh Mở
            return pass
        }
        let mods: CGEventFlags = [.maskCommand, .maskShift, .maskAlternate, .maskControl]
        guard finderFront, e.flags.intersection(mods).isEmpty, shouldOpen() else { return pass }
        if e.getIntegerValueField(.keyboardEventAutorepeat) != 0 { return nil }   // giữ Enter: không mở liên tục
        converting = true
        sendOpen()
        return nil
    }

    /// Gửi ⌘↓ (lệnh "Mở" của Finder) thay cho Enter
    private func sendOpen() {
        let src = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let ev = CGEvent(keyboardEventSource: src, virtualKey: 125, keyDown: down) else { continue }
            ev.flags = [.maskCommand, .maskSecondaryFn, .maskNumericPad]
            ev.postToPid(finderPid)
        }
    }

    /// Không đổi Enter khi đang gõ chữ (đổi tên, tìm kiếm, Đi tới thư mục…) hoặc đang ở hộp thoại
    private func shouldOpen() -> Bool {
        let app = AXUIElementCreateApplication(finderPid)
        AXUIElementSetMessagingTimeout(app, 0.15)
        if let f = axf(app, kAXFocusedUIElementAttribute) {
            let el = f as! AXUIElement
            let role = axf(el, kAXRoleAttribute) as? String ?? ""
            if ["AXTextField", "AXTextArea", "AXComboBox", "AXSearchField"].contains(role) { return false }
            if (axf(el, kAXSubroleAttribute) as? String) == "AXSearchField" { return false }
        }
        if let w = axf(app, kAXFocusedWindowAttribute) {
            let win = w as! AXUIElement
            if let sr = axf(win, kAXSubroleAttribute) as? String, ["AXDialog", "AXSystemDialog", "AXFloatingWindow"].contains(sr) { return false }
            if let kids = axf(win, kAXChildrenAttribute) as? [AXUIElement],
               kids.contains(where: { (axf($0, kAXRoleAttribute) as? String) == "AXSheet" }) { return false }
        }
        return true
    }

    // MARK: thông tin khi dừng chuột

    private func mouseEvent(_ e: NSEvent) {
        hoverWork?.cancel()
        switch e.type {
        case .leftMouseDown:
            // bấm 1 lần vào file: hiện ô thông tin đứng yên cạnh file đó (đợi Finder chọn xong)
            tip.hide()
            let w = DispatchWorkItem { [weak self] in self?.inspect(pinned: true) }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
        case .mouseMoved:
            tip.mouseMoved(to: NSEvent.mouseLocation)
            let w = DispatchWorkItem { [weak self] in self?.inspect(pinned: false) }
            hoverWork = w
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: w)
        default:
            tip.hide()                                   // chuột phải / cuộn / gõ phím: ẩn
        }
    }

    private func inspect(pinned: Bool) {
        guard finderFront else { return }
        let m = NSEvent.mouseLocation
        let h = NSScreen.screens.first?.frame.height ?? 0
        var el: AXUIElement?
        let sys = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(sys, 0.2)
        guard AXUIElementCopyElementAtPosition(sys, Float(m.x), Float(h - m.y), &el) == .success, let el else { return }
        var pid: pid_t = 0
        AXUIElementGetPid(el, &pid)
        guard pid == finderPid, let (url, item) = fileURL(at: el) else { return }
        if tip.pinned && !pinned && tip.url == url { return }       // vẫn đang trên file đã bấm: giữ nguyên
        if pinned, let f = frameOf(item) {
            tip.show(url, at: NSPoint(x: f.minX - 14, y: f.minY + 12), pinned: true)   // ngay dưới file
        } else {
            tip.show(url, at: m, pinned: false)
        }
    }

    private func frameOf(_ e: AXUIElement) -> CGRect? {
        guard let pv = axf(e, kAXPositionAttribute), let sv = axf(e, kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &p)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        let h = NSScreen.screens.first?.frame.height ?? 0
        return CGRect(x: p.x, y: h - p.y - s.height, width: s.width, height: s.height)
    }

    /// Tìm file dưới chuột: kiểu biểu tượng / màn hình nền có sẵn AXURL; kiểu danh sách thì ghép tên với thư mục đang mở
    private func fileURL(at start: AXUIElement) -> (URL, AXUIElement)? {
        var e = start
        for _ in 0..<5 {
            if let u = axf(e, kAXURLAttribute) as? NSURL, u.isFileURL { return (u as URL, e) }
            let role = axf(e, kAXRoleAttribute) as? String
            if role == "AXRow" { return rowURL(e).map { ($0, e) } }
            if role == "AXWindow" || role == "AXList" || role == "AXOutline" { return nil }
            guard let p = axf(e, kAXParentAttribute) else { return nil }
            e = p as! AXUIElement
        }
        return nil
    }

    private func rowURL(_ row: AXUIElement) -> URL? {
        if let u = axf(row, kAXURLAttribute) as? NSURL { return u as URL }
        guard let win = axf(row, kAXWindowAttribute), let doc = axf(win as! AXUIElement, kAXDocumentAttribute) as? String,
              let folder = URL(string: doc), folder.isFileURL,
              let cells = axf(row, kAXChildrenAttribute) as? [AXUIElement], let first = cells.first else { return nil }
        let texts = (axf(first, kAXChildrenAttribute) as? [AXUIElement]) ?? []
        guard let name = texts.lazy.compactMap({ axf($0, kAXValueAttribute) as? String }).first(where: { !$0.isEmpty }) else { return nil }
        let u = folder.appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: u.path) ? u : nil     // hàng ở thanh bên / thư mục mở rộng: bỏ qua
    }
}

// MARK: - Ô thông tin

final class HoverTipModel: ObservableObject {
    @Published var name = ""
    @Published var icon: NSImage?
    @Published var lines: [(String, String)] = []
}

private struct HoverTipView: View {
    @ObservedObject var m: HoverTipModel
    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                if let i = m.icon { Image(nsImage: i).resizable().frame(width: 18, height: 18) }
                Text(m.name).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            }
            ForEach(Array(m.lines.enumerated()), id: \.offset) { _, l in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(l.0).foregroundStyle(.secondary).frame(width: 66, alignment: .leading)
                    Text(l.1).monospacedDigit()
                }
                .font(.system(size: 11))
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 8)
        .frame(maxWidth: 340, alignment: .leading)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 9))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .fixedSize()
    }
}

final class HoverTip {
    private let model = HoverTipModel()
    private var panel: NSPanel?
    private var host: NSHostingView<HoverTipView>?
    private var shownAt: NSPoint?
    private(set) var url: URL?
    private(set) var pinned = false     // hiện do bấm vào file: không ẩn khi chuột xê dịch
    private var token = 0
    private var folderCache: [String: (size: Int64, count: Int, capped: Bool, at: Date)] = [:]

    func mouseMoved(to p: NSPoint) {
        guard let s = shownAt, !pinned else { return }
        if abs(p.x - s.x) > 6 || abs(p.y - s.y) > 6 { hide() }
    }

    func hide() {
        guard shownAt != nil || panel?.isVisible == true else { return }   // chưa hiện gì thì khỏi làm
        token += 1
        shownAt = nil
        url = nil
        pinned = false
        panel?.orderOut(nil)
    }

    func show(_ u: URL, at p: NSPoint, pinned pin: Bool) {
        token += 1
        let tk = token
        url = u
        shownAt = p
        pinned = pin
        let fm = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .totalFileAllocatedSizeKey,
                                         .contentModificationDateKey, .localizedTypeDescriptionKey, .contentTypeKey]
        let rv = try? u.resourceValues(forKeys: keys)
        let isDir = (rv?.isDirectory ?? false)
        model.name = fm.displayName(atPath: u.path)
        model.icon = NSWorkspace.shared.icon(forFile: u.path)
        var lines: [(String, String)] = []
        if let k = rv?.localizedTypeDescription { lines.append(("Loại", k)) }
        if isDir {
            if let c = folderCache[u.path], Date().timeIntervalSince(c.at) < 300 {   // nhớ 5 phút
                lines.append(("Dung lượng", Self.bytes(c.size) + (c.capped ? "+" : "")))
                lines.append(("Bên trong", "\(c.count) mục" + (c.capped ? "+" : "")))
            } else {
                lines.append(("Dung lượng", "đang tính…"))
                let direct = (try? fm.contentsOfDirectory(atPath: u.path))?.count ?? 0
                lines.append(("Bên trong", "\(direct) mục"))
                sumFolder(u, token: tk)
            }
        } else if let s = rv?.fileSize {
            lines.append(("Dung lượng", Self.bytes(Int64(s))))
        }
        if let t = rv?.contentType {
            if t.conforms(to: .image), let src = CGImageSourceCreateWithURL(u as CFURL, nil),
               let pr = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
               let w = pr[kCGImagePropertyPixelWidth] as? Int, let h = pr[kCGImagePropertyPixelHeight] as? Int {
                lines.append(("Kích thước", "\(w) × \(h) px"))
            }
            if t.conforms(to: .audiovisualContent) { mediaInfo(u, token: tk) }
        }
        if let d = rv?.contentModificationDate {
            lines.append(("Sửa lúc", d.formatted(date: .abbreviated, time: .shortened)))
        }
        model.lines = lines
        present(at: p)
    }

    private func present(at p: NSPoint) {
        if panel == nil {
            let h = NSHostingView(rootView: HoverTipView(m: model))
            let pn = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            pn.isOpaque = false
            pn.backgroundColor = .clear
            pn.hasShadow = true
            pn.level = .popUpMenu
            pn.ignoresMouseEvents = true
            pn.isReleasedWhenClosed = false
            pn.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
            pn.contentView = h
            panel = pn
            host = h
        }
        guard let pn = panel, let h = host else { return }
        h.layoutSubtreeIfNeeded()
        let size = h.fittingSize
        let vf = (NSScreen.screens.first { NSMouseInRect(p, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        var o = NSPoint(x: p.x + 14, y: p.y - 18 - size.height)           // dưới-phải con trỏ
        if o.x + size.width > vf.maxX - 4 { o.x = p.x - 14 - size.width }
        if o.y < vf.minY + 4 { o.y = p.y + 18 }
        pn.setFrame(NSRect(origin: o, size: size), display: true)
        pn.orderFrontRegardless()
    }

    private func refit() {
        guard let p = shownAt, panel?.isVisible == true else { return }
        present(at: p)
    }

    /// Tính dung lượng thư mục ở luồng nền; thư mục quá lớn thì dừng sau 2 giây và ghi "+"
    private func sumFolder(_ u: URL, token tk: Int) {
        DispatchQueue.global(qos: .background).async { [weak self] in   // ưu tiên thấp nhất, chạy trên nhân tiết kiệm điện
            let start = Date()
            var total: Int64 = 0, count = 0, capped = false
            let en = FileManager.default.enumerator(at: u, includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileSizeKey],
                                                     options: [], errorHandler: { _, _ in true })
            while let f = en?.nextObject() as? URL {
                count += 1
                let v = try? f.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileSizeKey])
                total += Int64(v?.totalFileAllocatedSize ?? v?.fileSize ?? 0)
                if count % 500 == 0, Date().timeIntervalSince(start) > 2 { capped = true; break }
                if self == nil || self!.token != tk { return }               // chuột đã đi chỗ khác
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.folderCache[u.path] = (total, count, capped, Date())
                guard tk == self.token else { return }
                self.set("Dung lượng", Self.bytes(total) + (capped ? "+" : ""))
                self.set("Bên trong", "\(count) mục" + (capped ? "+" : "") + " (kể cả thư mục con)")
                self.refit()
            }
        }
    }

    private func mediaInfo(_ u: URL, token tk: Int) {
        Task { @MainActor in
            let a = AVURLAsset(url: u)
            guard let d = try? await a.load(.duration), d.seconds.isFinite, d.seconds > 0, tk == self.token else { return }
            var text = TimerModel.fmt(d.seconds)
            if let v = try? await a.loadTracks(withMediaType: .video).first,
               let sz = try? await v.load(.naturalSize), tk == self.token {
                text += "  ·  \(Int(abs(sz.width))) × \(Int(abs(sz.height)))"
            }
            guard tk == self.token else { return }
            let i = self.model.lines.firstIndex { $0.0 == "Sửa lúc" } ?? self.model.lines.count
            self.model.lines.insert(("Thời lượng", text), at: i)
            self.refit()
        }
    }

    private func set(_ k: String, _ v: String) {
        if let i = model.lines.firstIndex(where: { $0.0 == k }) { model.lines[i].1 = v }
    }

    static func bytes(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
}
