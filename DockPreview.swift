// Rê chuột lên icon app ở Dock → hiện ảnh xem trước các cửa sổ của app đó (giống thanh tác vụ Windows).
// Bấm ảnh để mở đúng cửa sổ, nút × để đóng cửa sổ.
// - Biết chuột đang ở icon nào nhờ quyền Trợ năng (Dock báo "mục đang chọn" thay đổi), không phải dò chuột liên tục.
// - Ảnh cửa sổ cần quyền Ghi màn hình; chưa có quyền thì vẫn hiện danh sách tên cửa sổ.
// - Chỉ chụp ảnh lúc bảng hiện lên; để không thì không tốn gì.

import AppKit
import SwiftUI
import ScreenCaptureKit
import Carbon.HIToolbox

@_silgen_name("_AXUIElementGetWindow")
private func _AXUIElementGetWindow(_ e: AXUIElement, _ id: UnsafeMutablePointer<CGWindowID>) -> AXError

private func ax(_ e: AXUIElement, _ a: String) -> AnyObject? {
    var v: AnyObject?
    return AXUIElementCopyAttributeValue(e, a as CFString, &v) == .success ? v : nil
}

final class DockPreviewModel: ObservableObject {
    struct Item: Identifiable {
        let id: CGWindowID
        var title: String
        var image: NSImage?
        var minimized: Bool
    }
    @Published var items: [Item] = []
    @Published var cardWidth: CGFloat = 220
    @Published var ram = ""          // RAM cả app đang chiếm (gồm tiến trình phụ)
    var icon: NSImage?
    var appName = ""
    var onPick: ((CGWindowID) -> Void)?
    var onClose: ((CGWindowID) -> Void)?
    var onNew: (() -> Void)?
}

private struct DockPreviewView: View {
    @ObservedObject var m: DockPreviewModel
    var body: some View {
        HStack(spacing: 6) {
            ForEach(m.items) { DockPreviewCard(item: $0, m: m) }
            NewWindowCard(m: m)
        }
        .padding(8)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
        .fixedSize()
    }
}

private struct DockPreviewCard: View {
    let item: DockPreviewModel.Item
    @ObservedObject var m: DockPreviewModel
    @State private var hover = false

    var body: some View {
        let w = m.cardWidth, h = (m.cardWidth * 0.62).rounded()
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                if let i = m.icon { Image(nsImage: i).resizable().frame(width: 14, height: 14) }
                Text(item.title.isEmpty ? m.appName : item.title)
                    .font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                Button { m.onClose?(item.id) } label: {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 16, height: 16).background(Circle().fill(Color.red.opacity(0.85)))
                }
                .buttonStyle(.plain).help("Đóng cửa sổ").opacity(hover ? 1 : 0)
            }
            .frame(width: w, height: 16)
            if !m.ram.isEmpty {
                HStack(spacing: 4) {
                    Image(systemName: "memorychip").font(.system(size: 9))
                    Text("RAM \(m.ram)").font(.system(size: 10)).monospacedDigit()
                }
                .foregroundStyle(.secondary)
                .frame(width: w, height: 12, alignment: .leading)
                .padding(.top, -3)
            }
            ZStack(alignment: .bottom) {
                if let img = item.image {
                    Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .clipShape(RoundedRectangle(cornerRadius: 4))
                        .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
                } else if let i = m.icon {
                    Image(nsImage: i).resizable().frame(width: 56, height: 56).opacity(0.75)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
                if item.minimized {
                    Text("đã thu nhỏ").font(.system(size: 9, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Capsule().fill(.black.opacity(0.55))).foregroundStyle(.white)
                        .padding(4)
                }
            }
            .frame(width: w, height: h)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 9).fill(hover ? Color.primary.opacity(0.13) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { m.onPick?(item.id) }
    }
}

/// Ô "+" cuối bảng: mở cửa sổ mới của app (như ⌘N trong app đó)
private struct NewWindowCard: View {
    @ObservedObject var m: DockPreviewModel
    @State private var hover = false

    var body: some View {
        let w = m.items.isEmpty ? 150 : min(m.cardWidth, 120), h = (m.cardWidth * 0.62).rounded()
        VStack(spacing: 6) {
            Text("Cửa sổ mới").font(.system(size: 11)).lineLimit(1).frame(height: 16)
            if !m.ram.isEmpty { Color.clear.frame(height: 12).padding(.top, -3) }
            ZStack {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(Color.primary.opacity(hover ? 0.45 : 0.25), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                Image(systemName: "plus").font(.system(size: 26, weight: .light))
                    .foregroundStyle(hover ? Color.accentColor : Color.secondary)
            }
            .frame(width: w, height: h)
        }
        .padding(7)
        .background(RoundedRectangle(cornerRadius: 9).fill(hover ? Color.primary.opacity(0.13) : .clear))
        .contentShape(Rectangle())
        .onHover { hover = $0 }
        .onTapGesture { m.onNew?() }
        .help("Mở cửa sổ mới của \(m.appName)")
    }
}

/// Nhận cú nhấp đầu tiên dù app ClipStack không ở phía trước
private final class ClickThroughHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class DockPreview: NSObject {
    static let shared = DockPreview()

    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "dockPreview") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "dockPreview"); newValue ? start() : stop() }
    }
    var hasScreenAccess: Bool { CGPreflightScreenCaptureAccess() }

    private enum Side { case bottom, left, right }
    private var observer: AXObserver?
    private var dockList: AXUIElement?
    private var launchObs: Any?
    private var pending: DispatchWorkItem?
    private var currentPid: pid_t?
    private var itemFrame: CGRect = .zero
    private var side: Side = .bottom
    private let model = DockPreviewModel()
    private var panel: NSPanel?
    private var host: ClickThroughHost<DockPreviewView>?
    private var watch: Timer?
    private var outsideSince: Date?
    private var clickMonitor: Any?
    private var thumbs: [CGWindowID: (img: NSImage, at: Date)] = [:]
    private var showToken = 0
    private var placedFor: pid_t?

    override init() {
        super.init()
        model.onPick = { [weak self] id in self?.pick(id) }
        model.onClose = { [weak self] id in self?.closeWindow(id) }
        model.onNew = { [weak self] in self?.newWindow() }
    }

    // MARK: theo dõi Dock

    func start() {
        guard enabled, observer == nil, AXIsProcessTrusted(),
              let dock = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dock").first else { return }
        let pid = dock.processIdentifier
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let kids = ax(app, kAXChildrenAttribute) as? [AXUIElement],
              let list = kids.first(where: { (ax($0, kAXRoleAttribute) as? String) == kAXListRole }) else { return }
        var obs: AXObserver?
        let cb: AXObserverCallback = { _, _, _, refcon in
            guard let refcon else { return }
            Unmanaged<DockPreview>.fromOpaque(refcon).takeUnretainedValue().hoverChanged()
        }
        guard AXObserverCreate(pid, cb, &obs) == .success, let obs else { return }
        AXObserverAddNotification(obs, list, kAXSelectedChildrenChangedNotification as CFString,
                                  Unmanaged.passUnretained(self).toOpaque())
        CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(obs), .defaultMode)
        observer = obs
        dockList = list
        if launchObs == nil {   // Dock khởi động lại (đổi cài đặt Dock…) thì gắn lại
            launchObs = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] n in
                guard (n.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.bundleIdentifier == "com.apple.dock" else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { self?.stop(); self?.start() }
            }
        }
        appLog("dock preview: bật, quyền ghi màn hình=\(hasScreenAccess)")
    }

    func stop() {
        if let o = observer { CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(o), .defaultMode) }
        observer = nil
        dockList = nil
        hide()
    }

    func requestScreenAccess() {
        if !CGRequestScreenCaptureAccess(),
           let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(u)
        }
    }

    private func hoverChanged() {
        pending?.cancel()
        guard let list = dockList,
              let sel = ax(list, kAXSelectedChildrenAttribute) as? [AXUIElement], let item = sel.first,
              (ax(item, kAXSubroleAttribute) as? String) == "AXApplicationDockItem",
              let url = (ax(item, kAXURLAttribute) as? NSURL) as URL?,
              let app = NSWorkspace.shared.runningApplications.first(where: {
                  $0.bundleURL?.standardizedFileURL.path == url.standardizedFileURL.path }),
              let frame = frameOf(item) else { return }   // không phải app đang chạy: bảng tự ẩn khi chuột rời đi
        let w = DispatchWorkItem { [weak self] in self?.show(app: app, item: frame) }
        pending = w
        DispatchQueue.main.asyncAfter(deadline: .now() + (panel?.isVisible == true ? 0.02 : 0.08), execute: w)
    }

    private func frameOf(_ e: AXUIElement) -> CGRect? {
        guard let pv = ax(e, kAXPositionAttribute), let sv = ax(e, kAXSizeAttribute) else { return nil }
        var p = CGPoint.zero, s = CGSize.zero
        AXValueGetValue(pv as! AXValue, .cgPoint, &p)
        AXValueGetValue(sv as! AXValue, .cgSize, &s)
        let h = NSScreen.screens.first?.frame.height ?? 0      // đổi từ toạ độ gốc trên-trái sang gốc dưới-trái
        return CGRect(x: p.x, y: h - p.y - s.height, width: s.width, height: s.height)
    }

    // MARK: hiện bảng

    private struct Win { let id: CGWindowID; var title: String; var sc: SCWindow?; let minimized: Bool }
    /// Danh sách đầy đủ mọi cửa sổ (kể cả màn hình ảo khác) rất chậm (~0,7 giây) nên lấy ngầm và dùng lại
    private var allSC: [CGWindowID: SCWindow] = [:]
    private var allSCAt = Date.distantPast
    private var allSCLoading = false

    private func show(app: NSRunningApplication, item f: CGRect) {
        guard NSMouseInRect(NSEvent.mouseLocation, f.insetBy(dx: -4, dy: -4), false) else { return }
        let pid = app.processIdentifier
        if currentPid == pid, panel?.isVisible == true { return }
        currentPid = pid
        itemFrame = f
        showToken += 1
        let token = showToken
        model.icon = app.icon
        model.appName = app.localizedName ?? ""
        updateRAM(pid, token: token)

        // 1) Hiện ngay bằng danh sách từ Trợ năng (vài mili giây) + ảnh cũ nếu có
        var wins = axWindows(pid)
        for i in wins.indices { wins[i].sc = allSC[wins[i].id] }
        for w in allSC.values where w.owningApplication?.processID == pid && !wins.contains(where: { $0.id == w.windowID })
            && Self.isRealWindow(w) && w.isActive && !(w.title ?? "").isEmpty {
            wins.append(Win(id: w.windowID, title: w.title ?? "", sc: w, minimized: false))   // cửa sổ ở màn hình ảo khác
        }
        apply(wins)
        guard hasScreenAccess else { return }

        Task { @MainActor in
            // 2) Cửa sổ đang hiện trên màn hình: lấy rất nhanh (~20 ms) rồi chụp ảnh luôn
            if let on = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: true) {
                guard token == self.showToken else { return }
                for w in on.windows where w.owningApplication?.processID == pid && Self.isRealWindow(w) {
                    self.allSC[w.windowID] = w
                    if let i = wins.firstIndex(where: { $0.id == w.windowID }) { wins[i].sc = w }
                    else { wins.append(Win(id: w.windowID, title: w.title ?? "", sc: w, minimized: false)) }
                }
                self.apply(wins)
                self.capture(wins, token: token)
            }
            // 3) Danh sách đầy đủ (chậm ~0,7 s) chỉ khi cần: app có cửa sổ thu nhỏ / ở màn hình ảo khác
            let needFull = wins.isEmpty || wins.contains { $0.sc == nil }
            if needFull, Date().timeIntervalSince(self.allSCAt) > 8, !self.allSCLoading {
                self.allSCLoading = true
                let full = try? await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
                self.allSCLoading = false
                guard let full else { return }
                self.allSCAt = Date()
                self.allSC = Dictionary(full.windows.filter(Self.isRealWindow).map { ($0.windowID, $0) }, uniquingKeysWith: { a, _ in a })
                guard token == self.showToken else { return }
                var changed = false
                for w in self.allSC.values where w.owningApplication?.processID == pid {
                    if let i = wins.firstIndex(where: { $0.id == w.windowID }) {
                        if wins[i].sc == nil { wins[i].sc = w; changed = true }
                    } else if w.isActive && !(w.title ?? "").isEmpty {
                        wins.append(Win(id: w.windowID, title: w.title ?? "", sc: w, minimized: false)); changed = true
                    }
                }
                if changed { self.apply(wins); self.capture(wins, token: token) }
            }
        }
    }

    private var ramAt = Date.distantPast
    private func updateRAM(_ pid: pid_t, token: Int) {
        ramAt = Date()
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let text = AppMemory.text(AppMemory.footprint(of: pid))
            DispatchQueue.main.async {
                guard let self, token == self.showToken, self.model.ram != text else { return }
                let wasEmpty = self.model.ram.isEmpty
                self.model.ram = text
                if wasEmpty, self.panel?.isVisible == true { self.present() }   // thêm dòng RAM thì bảng cao hơn
            }
        }
    }

    private static func isRealWindow(_ w: SCWindow) -> Bool {
        w.windowLayer == 0 && w.frame.width >= 100 && w.frame.height >= 60
    }

    /// Đưa danh sách lên bảng (giữ ảnh đã có), không có cửa sổ nào thì ẩn
    private func apply(_ wins: [Win]) {
        let old = Dictionary(model.items.map { ($0.id, $0.image) }, uniquingKeysWith: { a, _ in a })
        let items = wins.map { w in
            DockPreviewModel.Item(id: w.id, title: w.title, image: (old[w.id] ?? nil) ?? thumbs[w.id]?.img, minimized: w.minimized)
        }
        // đổi icon (app khác) hoặc đổi số cửa sổ thì đặt lại vị trí cho đúng trên đầu icon
        let needPlace = items.count != model.items.count || panel?.isVisible != true || placedFor != currentPid
        model.items = items
        if needPlace { placedFor = currentPid; present() }
    }

    /// Cửa sổ thấy được qua Trợ năng (màn hình ảo hiện tại): tên + đã thu nhỏ chưa
    private func axWindows(_ pid: pid_t) -> [Win] {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.3)
        var out: [Win] = []
        for w in (ax(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? [] {
            var id: CGWindowID = 0
            guard _AXUIElementGetWindow(w, &id) == .success, id != 0 else { continue }
            if let sr = ax(w, kAXSubroleAttribute) as? String, sr != kAXStandardWindowSubrole { continue }
            out.append(Win(id: id, title: (ax(w, kAXTitleAttribute) as? String) ?? "", sc: nil,
                           minimized: (ax(w, kAXMinimizedAttribute) as? Bool) ?? false))
        }
        return out
    }

    private func capture(_ wins: [Win], token: Int) {
        let scale = panel?.screen?.backingScaleFactor ?? 2
        for w in wins {
            guard let sc = w.sc else { continue }
            if let t = thumbs[w.id], Date().timeIntervalSince(t.at) < 2 { continue }
            let maxW = model.cardWidth * scale, maxH = model.cardWidth * 0.62 * scale
            let k = min(maxW / sc.frame.width, maxH / sc.frame.height, scale)
            let cfg = SCStreamConfiguration()
            cfg.width = max(1, Int(sc.frame.width * k))
            cfg.height = max(1, Int(sc.frame.height * k))
            cfg.showsCursor = false
            cfg.ignoreShadowsSingleWindow = true
            let filter = SCContentFilter(desktopIndependentWindow: sc)
            Task { @MainActor in
                guard let cg = try? await SCScreenshotManager.captureImage(contentFilter: filter, configuration: cfg) else { return }
                let img = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
                self.thumbs[w.id] = (img, Date())
                guard token == self.showToken, let j = self.model.items.firstIndex(where: { $0.id == w.id }) else { return }
                self.model.items[j].image = img
            }
        }
    }

    private func present() {
        let screen = NSScreen.screens.first { $0.frame.intersects(itemFrame) } ?? NSScreen.main
        guard let sf = screen?.frame, let vf = screen?.visibleFrame else { return }
        side = itemFrame.minY - sf.minY < 160 ? .bottom : (itemFrame.minX - sf.minX < 160 ? .left : .right)
        // thu nhỏ thẻ cho vừa màn hình khi app mở nhiều cửa sổ
        let n = CGFloat(max(model.items.count, 1))
        let avail = side == .bottom ? vf.width - 40 : vf.width - itemFrame.width - 60
        model.cardWidth = max(110, min(220, ((avail - 16) / n - 20).rounded(.down)))

        if panel == nil {
            let h = ClickThroughHost(rootView: DockPreviewView(m: model))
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
        var o: NSPoint
        switch side {
        case .bottom: o = NSPoint(x: itemFrame.midX - size.width / 2, y: itemFrame.maxY + 6)
        case .left: o = NSPoint(x: itemFrame.maxX + 6, y: itemFrame.midY - size.height / 2)
        case .right: o = NSPoint(x: itemFrame.minX - 6 - size.width, y: itemFrame.midY - size.height / 2)
        }
        o.x = min(max(o.x, vf.minX + 6), vf.maxX - size.width - 6)
        o.y = min(max(o.y, vf.minY + 6), vf.maxY - size.height - 6)
        p.setFrame(NSRect(origin: o, size: size), display: true)
        p.orderFrontRegardless()
        startWatching()
    }

    /// Chỉ chạy khi bảng đang hiện: chuột rời cả icon lẫn bảng thì ẩn
    private func startWatching() {
        outsideSince = nil
        if watch == nil {
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.checkMouse() }
            RunLoop.main.add(t, forMode: .common)
            watch = t
        }
        if clickMonitor == nil {
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                DispatchQueue.main.async { self?.hide() }   // bấm vào icon Dock hoặc nơi khác
            }
        }
    }

    private func checkMouse() {
        guard let p = panel?.frame else { hide(); return }
        if let pid = currentPid, Date().timeIntervalSince(ramAt) > 2 { updateRAM(pid, token: showToken) }
        let m = NSEvent.mouseLocation
        let item = itemFrame.insetBy(dx: -4, dy: -4)
        let bridge: CGRect
        switch side {   // dải nối giữa icon và bảng để rê chuột lên không bị tắt giữa chừng
        case .bottom: bridge = CGRect(x: item.minX, y: item.minY, width: item.width, height: max(0, p.minY - item.minY) + 4)
        case .left: bridge = CGRect(x: item.minX, y: item.minY, width: max(0, p.minX - item.minX) + 4, height: item.height)
        case .right: bridge = CGRect(x: p.maxX - 4, y: item.minY, width: max(0, item.maxX - p.maxX) + 4, height: item.height)
        }
        if NSMouseInRect(m, p.insetBy(dx: -6, dy: -6), false) || NSMouseInRect(m, bridge, false) {
            outsideSince = nil
        } else if let s = outsideSince {
            if Date().timeIntervalSince(s) > 0.25 { hide() }
        } else {
            outsideSince = Date()
        }
    }

    func hide() {
        pending?.cancel()
        showToken += 1
        currentPid = nil
        panel?.orderOut(nil)
        watch?.invalidate(); watch = nil
        if let c = clickMonitor { NSEvent.removeMonitor(c); clickMonitor = nil }
        if !model.items.isEmpty { model.items = [] }
        // chỉ giữ vài ảnh mới (≤ 60 giây, tối đa 12) để rê lại thấy ngay, còn lại bỏ cho nhẹ bộ nhớ
        let keep = thumbs.filter { Date().timeIntervalSince($0.value.at) < 60 }.sorted { $0.value.at > $1.value.at }.prefix(12)
        thumbs = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
    }

    // MARK: bấm / đóng

    private func axWindow(_ pid: pid_t, _ id: CGWindowID) -> AXUIElement? {
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.5)
        return ((ax(appEl, kAXWindowsAttribute) as? [AXUIElement]) ?? []).first {
            var wid: CGWindowID = 0
            return _AXUIElementGetWindow($0, &wid) == .success && wid == id
        }
    }

    private func pick(_ id: CGWindowID) {
        guard let pid = currentPid else { return }
        let app = NSRunningApplication(processIdentifier: pid)
        if let w = axWindow(pid, id) {
            if (ax(w, kAXMinimizedAttribute) as? Bool) == true {
                AXUIElementSetAttributeValue(w, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
            }
            AXUIElementSetAttributeValue(w, kAXMainAttribute as CFString, kCFBooleanTrue)
            AXUIElementPerformAction(w, kAXRaiseAction as CFString)
        }
        app?.activate()
        hide()
    }

    /// Ô "+": bấm mục có phím tắt ⌘N trong menu của app (Cửa sổ mới / Tài liệu mới…), không có thì gửi ⌘N
    private func newWindow() {
        guard let pid = currentPid, let app = NSRunningApplication(processIdentifier: pid) else { return }
        hide()
        app.activate()
        let appEl = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(appEl, 0.5)
        if let bar = ax(appEl, kAXMenuBarAttribute), let tops = ax(bar as! AXUIElement, kAXChildrenAttribute) as? [AXUIElement] {
            for top in tops.dropFirst() {               // bỏ menu Apple; menu Tệp/File thường đứng thứ 2
                guard let menu = (ax(top, kAXChildrenAttribute) as? [AXUIElement])?.first,
                      let items = ax(menu, kAXChildrenAttribute) as? [AXUIElement] else { continue }
                for it in items where (ax(it, kAXMenuItemCmdCharAttribute) as? String)?.uppercased() == "N"
                    && (ax(it, kAXMenuItemCmdModifiersAttribute) as? Int) == 0 && (ax(it, kAXEnabledAttribute) as? Bool) != false {
                    AXUIElementPerformAction(it, kAXPressAction as CFString)
                    return
                }
            }
        }
        // không tìm thấy trong menu: đợi app lên trước rồi gửi ⌘N
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            let src = CGEventSource(stateID: .combinedSessionState)
            for down in [true, false] {
                let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_N), keyDown: down)
                e?.flags = .maskCommand
                e?.postToPid(pid)
            }
        }
    }

    private func closeWindow(_ id: CGWindowID) {
        guard let pid = currentPid, let w = axWindow(pid, id),
              let btn = ax(w, kAXCloseButtonAttribute) else { return }
        AXUIElementPerformAction(btn as! AXUIElement, kAXPressAction as CFString)
        model.items.removeAll { $0.id == id }
        thumbs[id] = nil
        if model.items.isEmpty { hide() } else { present() }
    }
}
