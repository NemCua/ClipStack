// Clipboard 2: một clipboard riêng, không đụng tới clipboard của macOS
//   ⇧⌘C  chép chữ đang bôi đen vào Clipboard 2 (clipboard thường giữ nguyên)
//   ⇧⌘X  bật chế độ gõ: bấm phím nào cũng gõ ra lần lượt từng ký tự đã lưu
//   `    tắt chế độ gõ, phần chưa gõ được giữ lại trong Clipboard 2
import AppKit
import SwiftUI
import Carbon.HIToolbox

final class Clip2 {
    static let shared = Clip2()

    private let d = UserDefaults.standard
    /// Phần chữ còn chờ gõ
    private(set) var text: String {
        get { d.string(forKey: "clip2.text") ?? "" }
        set { d.set(newValue, forKey: "clip2.text") }
    }
    /// Bản đầy đủ lúc chép (gõ hết thì nạp lại bản này)
    private var full: String {
        get { d.string(forKey: "clip2.full") ?? "" }
        set { d.set(newValue, forKey: "clip2.full") }
    }

    private(set) var typing = false
    private var chars: [Character] = []
    private var steps: [Clip2Step] = []
    private var idx = 0 { didSet { showWord() } }
    /// Chữ ứng với từng bước (để hiện trên thanh menu)
    private var stepWord: [String] = []
    private var shownWord: String?
    /// Báo chữ đang gõ cho thanh menu (nil = tắt)
    var onWord: ((String?) -> Void)?
    /// Vị trí trong chữ gốc ứng với số bước đã gõ
    private var pos: Int { idx == 0 ? 0 : steps[idx - 1].end }
    /// Tách dấu thanh (sắc, huyền, hỏi, ngã, nặng) thành một lần bấm riêng ở cuối chữ
    static var splitTone: Bool {
        get { UserDefaults.standard.object(forKey: "clip2.splitTone") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "clip2.splitTone") }
    }
    private static let marker: Int64 = 0x434C5032   // đánh dấu phím do ClipStack gửi, để bộ lọc bỏ qua
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var savedInput: TISInputSource?
    private let badge = Clip2Badge()

    // MARK: chép

    func copySelection() {
        if typing { stop() }
        Selection.grab { [weak self] s in
            guard let self else { return }
            guard let s, !s.isEmpty else {
                appLog("clip2: không lấy được chữ bôi đen trong \(NSWorkspace.shared.frontmostApplication?.localizedName ?? "?")")
                HUD.shared.show("Chưa bôi đen chữ nào để chép vào Clipboard 2"); return
            }
            self.full = s; self.text = s
            HUD.shared.show("Đã chép vào Clipboard 2 · \(s.count) ký tự")
            appLog("clip2: chép \(s.count) ký tự")
        }
    }

    func clear() {
        if typing { stop() }
        text = ""; full = ""
        HUD.shared.show("Đã xoá Clipboard 2")
    }

    /// Đoạn đầu để hiện trong menu
    var preview: String {
        let t = text.replacingOccurrences(of: "\n", with: " ⏎ ")
        return t.isEmpty ? "(trống)" : (t.count > 40 ? String(t.prefix(40)) + "…" : t)
    }

    // MARK: chế độ gõ

    func toggleTyping() { typing ? stop() : start() }

    func start() {
        guard !typing else { return }
        if text.isEmpty, !full.isEmpty { text = full }
        guard !text.isEmpty else { HUD.shared.show("Clipboard 2 đang trống · bôi đen chữ rồi nhấn \(Shortcuts.label("clip2copy"))"); return }
        guard AXIsProcessTrusted() else {
            HUD.shared.show("Cần quyền Trợ năng để gõ thay bạn", for: 2.5)
            PermissionsWindow.shared.show(); return
        }
        chars = Array(text); steps = Clip2Step.plan(chars, splitTone: Self.splitTone)
        stepWord = Clip2Step.words(chars, steps)
        idx = 0
        let mask = CGEventMask(1 << CGEventType.keyDown.rawValue)
        let cb: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            return Unmanaged<Clip2>.fromOpaque(refcon).takeUnretainedValue().handle(type, event)
        }
        guard let t = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                        eventsOfInterest: mask, callback: cb,
                                        userInfo: Unmanaged.passUnretained(self).toOpaque()) else {
            HUD.shared.show("Không bật được chế độ gõ (thiếu quyền Trợ năng?)"); return
        }
        tap = t
        source = CFMachPortCreateRunLoopSource(nil, t, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: t, enable: true)
        // Bộ gõ tiếng Việt (Telex…) sẽ biến chữ gõ ra: tạm chuyển sang bàn phím ABC, tắt thì trả lại
        let cur = TISCopyCurrentKeyboardInputSource().takeRetainedValue()
        let abc = TISCopyCurrentASCIICapableKeyboardLayoutInputSource().takeRetainedValue()
        if !CFEqual(cur, abc) { savedInput = cur; TISSelectInputSource(abc) }
        typing = true
        showWord()
        badge.show(left: steps.count)
        appLog("clip2: bật gõ, \(chars.count) ký tự, \(steps.count) lần bấm")
    }

    /// Tắt chế độ gõ; phần chưa gõ ở lại Clipboard 2
    func stop(finished: Bool = false) {
        guard typing else { return }
        typing = false
        if let s = source { CFRunLoopRemoveSource(CFRunLoopGetMain(), s, .commonModes) }
        if let t = tap { CGEvent.tapEnable(tap: t, enable: false); CFMachPortInvalidate(t) }
        tap = nil; source = nil
        shownWord = nil; onWord?(nil)
        if let s = savedInput { TISSelectInputSource(s); savedInput = nil }
        badge.hide()
        if finished {
            text = full
            HUD.shared.show("Đã gõ hết Clipboard 2 · nhấn \(Shortcuts.label("clip2type")) để gõ lại từ đầu", for: 2.5)
        } else {
            text = String(chars[pos...])
            HUD.shared.show("Đã tắt · Clipboard 2 còn \(chars.count - pos) ký tự", for: 1.8)
        }
        appLog("clip2: tắt gõ, còn \(text.count) ký tự")
    }

    private func showWord() {
        let w = typing && idx < stepWord.count ? stepWord[idx] : nil
        guard w != shownWord else { return }
        shownWord = w
        let cb = onWord
        if Thread.isMainThread { cb?(w) } else { DispatchQueue.main.async { cb?(w) } }
    }

    /// Phím đi thẳng như thường: mũi tên, Esc, F1–F20, Home/End/PgUp/PgDn, xoá xuôi
    private static let passKeys: Set<Int64> = [123, 124, 125, 126, 53, 115, 119, 116, 121, 117, 114,
                                                122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90]

    private func handle(_ type: CGEventType, _ e: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(e)
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let t = tap { CGEvent.tapEnable(tap: t, enable: true) }
            return pass
        }
        guard type == .keyDown, typing else { return pass }
        if e.getIntegerValueField(.eventSourceUserData) == Self.marker { return pass }
        // phím tắt có ⌘ / ⌃ vẫn dùng bình thường (⌘S, ⌘Tab…)
        if !e.flags.intersection([.maskCommand, .maskControl]).isEmpty { return pass }
        let key = e.getIntegerValueField(.keyboardEventKeycode)
        if Self.passKeys.contains(key) { return pass }
        if key == Int64(kVK_ANSI_Grave) {                       // ` : tắt
            DispatchQueue.main.async { self.stop() }
            return nil
        }
        guard idx < steps.count else { return nil }
        let st = steps[idx]; idx += 1
        let left = steps.count - idx
        if left == 0 { DispatchQueue.main.async { self.stop(finished: true) } }
        else { DispatchQueue.main.async { self.badge.update(left: left) } }
        if idx % 25 == 0 { DispatchQueue.main.async { self.text = String(self.chars[self.pos...]) } }  // lỡ app tắt giữa chừng
        if st.back == 0 {
            // thay ký tự của phím vừa bấm bằng chữ kế tiếp đã lưu
            var u = Array(st.text.utf16)
            e.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u)
            e.flags = e.flags.subtracting([.maskShift, .maskAlternate, .maskAlphaShift])
            return pass
        }
        // bước bỏ dấu: xoá phần cuối chữ rồi gõ lại có dấu (như bộ gõ Telex)
        let src = CGEventSource(stateID: .privateState)
        func post(_ key: Int, _ text: String?) {
            for down in [true, false] {
                guard let k = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(key), keyDown: down) else { continue }
                k.flags = []
                k.setIntegerValueField(.eventSourceUserData, value: Self.marker)
                if let text { var u = Array(text.utf16); k.keyboardSetUnicodeString(stringLength: u.count, unicodeString: &u) }
                k.post(tap: .cgSessionEventTap)
            }
        }
        for _ in 0..<st.back { post(kVK_Delete, nil) }
        post(kVK_ANSI_A, st.text)
        return nil
    }
}

// MARK: - Nhãn nổi khi đang gõ

final class Clip2Badge {
    private var panel: NSPanel?
    private var host: NSHostingView<Label>?

    struct Label: View {
        var left: Int
        var body: some View {
            HStack(spacing: 10) {
                Image(systemName: "keyboard.badge.ellipsis").font(.system(size: 15, weight: .semibold)).foregroundStyle(.orange)
                Text("Đang gõ từ Clipboard 2 · còn \(left) lần bấm").font(.system(size: 13, weight: .semibold)).monospacedDigit()
                Text("` để tắt").font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                    .padding(.horizontal, 7).padding(.vertical, 2)
                    .background(Capsule().fill(Color.primary.opacity(0.1)))
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            .background(VisualEffect())
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.orange.opacity(0.6), lineWidth: 1.5))
            .fixedSize()
        }
    }

    func show(left: Int) {
        if panel == nil {
            let p = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
            p.level = .statusBar; p.ignoresMouseEvents = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            let h = NSHostingView(rootView: Label(left: left))
            p.contentView = h
            panel = p; host = h
        }
        update(left: left)
        panel?.orderFrontRegardless()
    }

    func update(left: Int) {
        guard let p = panel, let h = host else { return }
        h.rootView = Label(left: left)
        let size = h.fittingSize
        let screen = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            p.setFrame(NSRect(x: f.midX - size.width / 2, y: f.maxY - size.height - 10, width: size.width, height: size.height), display: true)
        }
    }

    func hide() { panel?.orderOut(nil) }
}

// MARK: - Menu 📋 → Clipboard 2

final class Clip2Submenu: NSMenu, NSMenuDelegate {
    private let previewItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let typeItem: NSMenuItem

    init() {
        typeItem = NSMenuItem(title: "Bật chế độ gõ từ Clipboard 2", action: #selector(Clip2Submenu.toggle), keyEquivalent: "")
        super.init(title: "Clipboard 2")
        delegate = self
        previewItem.isEnabled = false
        addItem(previewItem)
        addItem(.separator())
        let c = addItem(withTitle: "Chép chữ đang bôi đen", action: #selector(copySel), keyEquivalent: "")
        c.target = self; Shortcuts.tag(c, "clip2copy")
        typeItem.target = self; addItem(typeItem); Shortcuts.tag(typeItem, "clip2type")
        addItem(withTitle: "Xoá Clipboard 2", action: #selector(clearAll), keyEquivalent: "").target = self
    }
    required init(coder: NSCoder) { fatalError() }

    func menuWillOpen(_ menu: NSMenu) {
        previewItem.title = "Đang lưu: " + Clip2.shared.preview
        typeItem.state = Clip2.shared.typing ? .on : .off
    }
    @objc private func copySel() { Clip2.shared.copySelection() }
    @objc private func toggle() { Clip2.shared.toggleTyping() }
    @objc private func clearAll() { Clip2.shared.clear() }
}

// MARK: - Các lần bấm

/// Một lần bấm phím trong chế độ gõ: xoá `back` ký tự rồi gõ `text`
struct Clip2Step {
    let text: String
    let back: Int
    let end: Int          // vị trí trong chữ gốc sau bước này

    private static let tones: Set<UInt32> = [0x0301, 0x0300, 0x0309, 0x0303, 0x0323]   // sắc huyền hỏi ngã nặng
    /// Loại dấu theo thứ tự gõ ở cuối chữ (như Telex): 0 đ (dd) · 1 mũ â ê ô (aa) · 2 trăng ă (aw) · 3 móc ơ ư (w) · 4 dấu thanh
    private static func markClass(_ v: UInt32) -> Int? {
        switch v { case 0x0302: return 1; case 0x0306: return 2; case 0x031B: return 3; default: return tones.contains(v) ? 4 : nil }
    }

    /// Một chữ cái tách thành: phần gốc + các dấu (theo loại)
    private struct Letter {
        var base: [Unicode.Scalar] = []
        var marks: [(Int, Unicode.Scalar)] = []
        var stroke = false, upper = false          // đ / Đ
        init(_ c: Character) {
            if c == "đ" || c == "Đ" { stroke = true; upper = c == "Đ"; return }
            for u in String(c).decomposedStringWithCanonicalMapping.unicodeScalars {
                if let k = markClass(u.value) { marks.append((k, u)) } else { base.append(u) }
            }
        }
        var classes: Set<Int> { Set(marks.map(\.0) + (stroke ? [0] : [])) }
        /// Chữ khi đã gõ tới loại dấu `upTo` (-1 = chưa dấu nào)
        func render(_ upTo: Int) -> String {
            if stroke { return upTo >= 0 ? (upper ? "Đ" : "đ") : (upper ? "D" : "d") }
            var v = String.UnicodeScalarView()
            v.append(contentsOf: base)
            for (k, u) in marks where k <= upTo { v.append(u) }
            return String(v).precomposedStringWithCanonicalMapping
        }
    }

    /// Cụm đang gõ ứng với từng bước: cả cụm liền nhau kèm dấu câu, vd "(chúng)," · dấu cách → cụm kế tiếp
    static func words(_ chars: [Character], _ steps: [Clip2Step]) -> [String] {
        var wordAt = [String](repeating: "", count: chars.count)
        var i = 0
        while i < chars.count {
            guard !chars[i].isWhitespace else { i += 1; continue }
            var j = i
            while j < chars.count && !chars[j].isWhitespace { j += 1 }
            let w = String(chars[i..<j])
            for k in i..<j { wordAt[k] = w }
            i = j
        }
        var next = ""
        var after = [String](repeating: "", count: chars.count)     // cụm đầu tiên từ vị trí k trở đi
        for k in stride(from: chars.count - 1, through: 0, by: -1) { if !wordAt[k].isEmpty { next = wordAt[k] }; after[k] = next }
        return steps.map { s in
            let k = max(0, s.end - 1)
            return k < chars.count ? (wordAt[k].isEmpty ? after[k] : wordAt[k]) : ""
        }
    }

    /// Gõ như Telex, dấu nào cũng là một lần bấm riêng ở cuối chữ:
    /// "CHÚNG" = C H U N G + sắc (6) · "những" = n h u n g + móc + ngã (7) · "được" = d u o c + đ + móc + nặng (7)
    static func plan(_ chars: [Character], splitTone: Bool) -> [Clip2Step] {
        var out: [Clip2Step] = []
        var i = 0
        while i < chars.count {
            let c = chars[i]
            guard splitTone, c.isLetter else {
                out.append(.init(text: (c == "\n" || c == "\r\n") ? "\r" : String(c), back: 0, end: i + 1)); i += 1; continue
            }
            var j = i
            while j < chars.count && chars[j].isLetter { j += 1 }        // một chữ (từ i tới j)
            let letters = chars[i..<j].map(Letter.init)
            var state = letters.map { $0.render(-1) }
            for (n, s) in state.enumerated() { out.append(.init(text: s, back: 0, end: i + n + 1)) }
            for k in letters.reduce(into: Set<Int>(), { $0.formUnion($1.classes) }).sorted() {
                let next = letters.map { $0.render(k) }
                guard let f = next.indices.first(where: { next[$0] != state[$0] }) else { continue }
                // xoá từ chữ đầu tiên đổi tới cuối chữ rồi gõ lại có thêm dấu này
                out.append(.init(text: next[f...].joined(), back: next.count - f, end: j))
                state = next
            }
            i = j
        }
        return out
    }
}
