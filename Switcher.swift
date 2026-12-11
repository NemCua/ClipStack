// ⌘Tab có ảnh xem trước từng cửa sổ (giống Alt+Tab của Windows), thay cho ⌘Tab chỉ có icon của macOS.
// Giữ ⌘, bấm Tab để chọn tiếp (⇧Tab / ← lùi lại, ↑↓ đổi hàng), nhả ⌘ để chuyển. Esc để hủy. Bấm chuột vào ảnh cũng được.
// Bấm ⌘Tab nhanh rồi nhả ngay: chuyển về cửa sổ vừa dùng trước đó, không hiện bảng.
// Để không thì chỉ có bộ lọc phím (rất nhẹ); chỉ chụp ảnh lúc bảng mở.

import AppKit
import SwiftUI
import ScreenCaptureKit

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

private func axv(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}

final class SwitcherModel: ObservableObject {
    struct Entry: Identifiable {
        let id: String
        let windowID: CGWindowID?
        let pid: pid_t
        var title: String
        let appName: String
        let icon: NSImage?
        var image: NSImage?
        var note: String?
    }
    @Published var entries: [Entry] = []
    @Published var selected = 0
    @Published var cardWidth: CGFloat = 200
    @Published var columns = 5
    var onPick: ((Int) -> Void)?
    var onHover: ((Int) -> Void)?
}

struct SwitcherView: View {
    @ObservedObject var m: SwitcherModel
    var body: some View {
        let cols = max(1, min(m.columns, m.entries.count))
        let rows = stride(from: 0, to: m.entries.count, by: cols).map { Array($0..<min($0 + cols, m.entries.count)) }
        VStack(alignment: .leading, spacing: 8) {
            ForEach(rows, id: \.first) { row in
                HStack(spacing: 8) {
                    ForEach(row, id: \.self) { i in
                        SwitcherCard(e: m.entries[i], selected: i == m.selected, w: m.cardWidth)
                            .onHover { if $0 { m.onHover?(i) } }
                            .onTapGesture { m.onPick?(i) }
                    }
                }
            }
        }
        .padding(12)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .fixedSize()
    }
}

private struct SwitcherCard: View {
    let e: SwitcherModel.Entry
    let selected: Bool
    let w: CGFloat
    var body: some View {
        VStack(spacing: 6) {
            ZStack(alignment: .bottom) {
                if let img = e.image {
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 5))
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                } else if let i = e.icon {
                    Image(nsImage: i).resizable().frame(width: 64, height: 64)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if let n = e.note {
                    Text(n).font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55))).foregroundStyle(.white)
                        .padding(4)
                }
            }
            .frame(width: w, height: (w * 0.62).rounded())
            HStack(spacing: 5) {
                if let i = e.icon { Image(nsImage: i).resizable().frame(width: 16, height: 16) }
                Text(e.title.isEmpty ? e.appName : e.title)
                    .font(.system(size: 11, weight: selected ? .semibold : .regular))
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .frame(width: w, height: 16)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Color.accentColor.opacity(0.28) : Color.clear))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Color.accentColor : Color.clear, lineWidth: 2))
        .contentShape(Rectangle())
    }
}

private final class SwitcherHost: NSHostingView<SwitcherView> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class WindowSwitcher {
    static let shared = WindowSwitcher()

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "cmdTabPreview") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "cmdTabPreview"); newValue ? start() : stop() }
    }

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var active = false
    private var shown = false
    private let model = SwitcherModel()
    private var panel: NSPanel?
    private var host: SwitcherHost?
    private var showWork: DispatchWorkItem?
    private var token = 0
    private var thumbs: [CGWindowID: (img: NSImage, at: Date)] = [:]
    private var capturing = Set<CGWindowID>()
    private var allSC: [CGWindowID: SCWindow] = [:]
    private var allSCAt = Date.distantPast
    private var allSCLoading = false

    init() {
        model.onPick = { [weak self] i in self?.model.selected = i; self?.commit() }
        model.onHover = { [weak self] i in if self?.shown == true { self?.model.selected = i } }
    }

    // MARK: bắt phím

    func start() {
        guard enabled, tap == nil, AXIsProcessTrusted() else { return }
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<WindowSwitcher>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: cb,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            appLog("cmdtab: không tạo được bộ lọc phím"); return
        }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        appLog("cmdtab: bật")
    }

    func stop() {
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        tap = nil; source = nil
        close()
    }

    private func handle(_ type: CGEventType, _ e: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(e)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return pass
        }
        let flags = e.flags
        let key = Int(e.getIntegerValueField(.keyboardEventKeycode))
        switch type {
        case .flagsChanged:
            if active && !flags.contains(.maskCommand) { commit() }   // nhả ⌘ → chuyển
            return pass
        case .keyDown:
            if key == 48, flags.contains(.maskCommand), !flags.contains(.maskControl), !flags.contains(.maskAlternate) {
                let back = flags.contains(.maskShift)
                if active { step(back ? -1 : 1) } else { begin(back: back) }
                return nil
            }
            guard active else { return pass }
            switch key {
            case 53: close()                              // Esc
            case 123, 50: step(-1)                        // ←, `
            case 124: step(1)                             // →
            case 126: step(-model.columns, wrap: false)   // ↑
            case 125: step(model.columns, wrap: false)    // ↓
            case 36, 76: commit()                         // ↩
            default: break
            }
            return nil                                    // bảng đang mở: không cho phím lọt xuống app
        case .keyUp:
            return active ? nil : pass
        default:
            return pass
        }
    }

    private func step(_ d: Int, wrap: Bool = true) {
        let n = model.entries.count
        guard n > 0 else { return }
        var i = model.selected + d
        if wrap { i = ((i % n) + n) % n } else { i = min(max(i, 0), n - 1) }
        model.selected = i
    }

    // MARK: mở bảng

    private func begin(back: Bool) {
        active = true
        token += 1
        let tk = token
        let entries = onScreenEntries()
        model.entries = entries
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let firstIsCurrent = entries.first?.pid == front
        if entries.count <= 1 { model.selected = 0 }
        else if back { model.selected = entries.count - 1 }
        else { model.selected = firstIsCurrent ? 1 : 0 }
        // Bấm nhanh rồi nhả thì không cần hiện bảng
        let w = DispatchWorkItem { [weak self] in self?.present() }
        showWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: w)
        // Phần chậm hơn làm sau, không giữ phím lại
        DispatchQueue.main.async { [weak self] in
            guard let self, tk == self.token else { return }
            self.addHiddenAndAppEntries()
            self.loadThumbs(tk)
        }
    }

    private func entry(_ id: CGWindowID?, _ app: NSRunningApplication, title: String, note: String?) -> SwitcherModel.Entry {
        SwitcherModel.Entry(id: id.map { "w\($0)" } ?? "a\(app.processIdentifier)", windowID: id, pid: app.processIdentifier,
                            title: title, appName: app.localizedName ?? "", icon: app.icon,
                            image: id.flatMap { thumbs[$0]?.img }, note: note)
    }

    private func regularApps() -> [pid_t: NSRunningApplication] {
        let me = ProcessInfo.processInfo.processIdentifier
        var apps: [pid_t: NSRunningApplication] = [:]
        for a in NSWorkspace.shared.runningApplications where a.activationPolicy == .regular && a.processIdentifier != me {
            apps[a.processIdentifier] = a
        }
        return apps
    }

    /// Cửa sổ đang hiện trên màn hình, theo thứ tự trước-sau (cửa sổ vừa dùng đứng đầu). Rất nhanh.
    private func onScreenEntries() -> [SwitcherModel.Entry] {
        let apps = regularApps()
        let info = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] ?? []
        var out: [SwitcherModel.Entry] = []
        for w in info {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, let app = apps[pid],
                  let id = w[kCGWindowNumber as String] as? CGWindowID,
                  let bd = w[kCGWindowBounds as String] as? NSDictionary,
                  let b = CGRect(dictionaryRepresentation: bd), b.width >= 100, b.height >= 60,
                  ((w[kCGWindowAlpha as String] as? Double) ?? 1) > 0.01 else { continue }
            out.append(entry(id, app, title: w[kCGWindowName as String] as? String ?? "", note: nil))
        }
        return out
    }

    /// Thêm cửa sổ đã thu nhỏ / app đang ẩn / màn hình ảo khác / app chưa có cửa sổ
    private func addHiddenAndAppEntries() {
        let apps = regularApps()
        var seen = Set(model.entries.compactMap(\.windowID))
        var extra: [SwitcherModel.Entry] = []
        for (pid, app) in apps {
            let el = AXUIElementCreateApplication(pid)
            AXUIElementSetMessagingTimeout(el, 0.15)
            for w in (axv(el, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
                var id: CGWindowID = 0
                guard _AXUIElementGetWindow(w, &id) == .success, id != 0, !seen.contains(id) else { continue }
                if let sr = axv(w, kAXSubroleAttribute) as? String, sr != kAXStandardWindowSubrole { continue }
                let minimized = (axv(w, kAXMinimizedAttribute) as? Bool) ?? false
                guard minimized || app.isHidden else { continue }
                seen.insert(id)
                extra.append(entry(id, app, title: axv(w, kAXTitleAttribute) as? String ?? "",
                                   note: minimized ? "đã thu nhỏ" : "đang ẩn"))
            }
        }
        extra += otherSpaceEntries(apps, seen: &seen)
        let withWindows = Set((model.entries + extra).map(\.pid))
        for app in apps.values.sorted(by: { ($0.localizedName ?? "") < ($1.localizedName ?? "") })
        where !withWindows.contains(app.processIdentifier) {
            extra.append(entry(nil, app, title: app.localizedName ?? "", note: "chưa mở cửa sổ"))
        }
        guard !extra.isEmpty else { return }
        model.entries += extra
        if shown { present() }
    }

    private func otherSpaceEntries(_ apps: [pid_t: NSRunningApplication], seen: inout Set<CGWindowID>) -> [SwitcherModel.Entry] {
        var out: [SwitcherModel.Entry] = []
        for w in allSC.values where !seen.contains(w.windowID) && !w.isOnScreen && w.isActive && !(w.title ?? "").isEmpty
            && w.windowLayer == 0 && w.frame.width >= 100 && w.frame.height >= 60 {
            guard let pid = w.owningApplication?.processID, let app = apps[pid] else { continue }
            seen.insert(w.windowID)
            out.append(entry(w.windowID, app, title: w.title ?? "", note: "màn hình khác"))
        }
        return out
    }

    // MARK: ảnh

    private func loadThumbs(_ tk: Int) {
        guard CGPreflightScreenCaptureAccess() else { return }
        Task { @MainActor in
            if let on = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) {
                for w in on.windows { self.allSC[w.windowID] = w }
                guard tk == self.token else { return }
                self.capture(tk)
            }
            // Danh sách đầy đủ (chậm) chạy ngầm, dùng cho cửa sổ ở màn hình ảo khác
            guard Date().timeIntervalSince(self.allSCAt) > 10, !self.allSCLoading else { return }
            self.allSCLoading = true
            let full = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
            self.allSCLoading = false
            guard let full else { return }
            self.allSCAt = Date()
            self.allSC = Dictionary(full.windows.filter { $0.windowLayer == 0 }.map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
            guard tk == self.token, self.active else { return }
            var seen = Set(self.model.entries.compactMap(\.windowID))
            let more = self.otherSpaceEntries(self.regularApps(), seen: &seen)
            if !more.isEmpty {
                // chèn trước các app chưa có cửa sổ
                let firstAppOnly = self.model.entries.firstIndex { $0.windowID == nil } ?? self.model.entries.count
                self.model.entries.insert(contentsOf: more, at: firstAppOnly)
                let pids = Set(more.map(\.pid))
                self.model.entries.removeAll { $0.windowID == nil && pids.contains($0.pid) }
                if self.shown { self.present() }
            }
            self.capture(tk)
        }
    }

    private func capture(_ tk: Int) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        for e in model.entries.prefix(40) {
            guard let id = e.windowID, let sc = allSC[id], !capturing.contains(id) else { continue }
            if let t = thumbs[id], Date().timeIntervalSince(t.at) < 1.5 { continue }
            let maxW = model.cardWidth * scale, maxH = model.cardWidth * 0.62 * scale
            let k = min(maxW / max(sc.frame.width, 1), maxH / max(sc.frame.height, 1), scale)
            let cfg = SCStreamConfiguration()
            cfg.width = max(1, Int(sc.frame.width * k))
            cfg.height = max(1, Int(sc.frame.height * k))
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: sc)
            capturing.insert(id)
            Task { @MainActor in
                defer { self.capturing.remove(id) }
                guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) else { return }
                let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                self.thumbs[id] = (img, Date())
                guard tk == self.token, let j = self.model.entries.firstIndex(where: { $0.windowID == id }) else { return }
                self.model.entries[j].image = img
            }
        }
    }

    // MARK: bảng

    private func present() {
        guard active, !model.entries.isEmpty else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        let n = model.entries.count
        // chọn cỡ thẻ để cả bảng vừa màn hình
        var cw: CGFloat = 200, cols = 1
        while true {
            cols = max(1, Int((vf.width * 0.9 - 24 + 8) / (cw + 14 + 8)))
            let rows = CGFloat((n + cols - 1) / cols)
            let h = rows * ((cw * 0.62).rounded() + 6 + 16 + 14) + (rows - 1) * 8 + 24
            if h <= vf.height * 0.85 || cw <= 110 { break }
            cw -= 10
        }
        if model.cardWidth != cw { model.cardWidth = cw }
        if model.columns != cols { model.columns = cols }

        if panel == nil {
            let h = SwitcherHost(rootView: SwitcherView(m: model))
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .popUpMenu
            p.isReleasedWhenClosed = false
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle, .transient]
            p.contentView = h
            panel = p
            host = h
        }
        guard let p = panel, let h = host else { return }
        h.layoutSubtreeIfNeeded()
        let size = h.fittingSize
        p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + vf.height * 0.05,
                          width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        shown = true
    }

    private func close() {
        active = false
        shown = false
        token += 1
        showWork?.cancel()
        panel?.orderOut(nil)
        if !model.entries.isEmpty { model.entries = [] }
        // giữ ảnh mới (≤ 60 giây, tối đa 16) để bấm ⌘Tab lại hiện ngay, còn lại bỏ cho nhẹ bộ nhớ
        let keep = thumbs.filter { Date().timeIntervalSince($0.value.at) < 60 }.sorted { $0.value.at > $1.value.at }.prefix(16)
        thumbs = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    private func commit() {
        guard active else { return }
        let e = model.entries.indices.contains(model.selected) ? model.entries[model.selected] : nil
        close()
        if let e { activate(e) }
    }

    private func activate(_ e: SwitcherModel.Entry) {
        guard let app = NSRunningApplication(processIdentifier: e.pid) else { return }
        if app.isHidden { app.unhide() }
        let appEl = AXUIElementCreateApplication(e.pid)
        AXUIElementSetMessagingTimeout(appEl, 0.3)
        AXUIElementSetAttributeValue(appEl, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        if let id = e.windowID,
           let w = ((axv(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? []).first(where: {
               var wid: CGWindowID = 0
               return _AXUIElementGetWindow($0, &wid) == .success && wid == id
           }) {
            if (axv(w, kAXMinimizedAttribute) as? Bool) == true {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        app.activate()
        // app chưa có cửa sổ nào (vd Finder): mở lại như bấm icon Dock
        if e.windowID == nil, let url = app.bundleURL {
            NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
        }
    }
}
