// Bảng phím tắt dùng chung: mặc định, đổi được, lưu vào UserDefaults, tự cập nhật chữ trong menu.
import AppKit
import Carbon.HIToolbox

/// Tổ hợp phím (modifier theo kiểu Carbon: cmdKey, shiftKey, optionKey, controlKey)
struct Combo: Codable, Equatable {
    var key: Int
    var mods: Int
    var char: String   // chữ hiển thị của phím chính, vd "R", "F5", "Space"

    var label: String {
        var s = ""
        if mods & controlKey != 0 { s += "⌃" }
        if mods & optionKey != 0 { s += "⌥" }
        if mods & shiftKey != 0 { s += "⇧" }
        if mods & cmdKey != 0 { s += "⌘" }
        return s + char
    }

    static func from(_ e: NSEvent) -> Combo {
        let f = e.modifierFlags
        var m = 0
        if f.contains(.command) { m |= cmdKey }
        if f.contains(.shift) { m |= shiftKey }
        if f.contains(.option) { m |= optionKey }
        if f.contains(.control) { m |= controlKey }
        return Combo(key: Int(e.keyCode), mods: m, char: keyName(Int(e.keyCode), e.charactersIgnoringModifiers))
    }

    static func keyName(_ code: Int, _ chars: String?) -> String {
        let special: [Int: String] = [
            kVK_Space: "Space", kVK_Return: "↩", kVK_Tab: "⇥", kVK_Delete: "⌫", kVK_ForwardDelete: "⌦",
            kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
            kVK_Home: "↖", kVK_End: "↘", kVK_PageUp: "⇞", kVK_PageDown: "⇟",
            kVK_F1: "F1", kVK_F2: "F2", kVK_F3: "F3", kVK_F4: "F4", kVK_F5: "F5", kVK_F6: "F6",
            kVK_F7: "F7", kVK_F8: "F8", kVK_F9: "F9", kVK_F10: "F10", kVK_F11: "F11", kVK_F12: "F12",
        ]
        if let s = special[code] { return s }
        return (chars ?? "?").uppercased()
    }
}

struct ShortcutDef {
    let name: String        // khoá lưu, trùng id video
    let id: UInt32          // id cho RegisterEventHotKey
    let title: String
    let def: Combo
    var editable = true
}

extension Notification.Name { static let shortcutsChanged = Notification.Name("ClipStackShortcutsChanged") }

enum Shortcuts {
    static let all: [ShortcutDef] = [
        .init(name: "history", id: 1, title: "Lịch sử đã chép", def: Combo(key: kVK_ANSI_V, mods: cmdKey | shiftKey, char: "V")),
        .init(name: "clip2copy", id: 12, title: "Chép vào Clipboard 2", def: Combo(key: kVK_ANSI_C, mods: cmdKey | shiftKey, char: "C")),
        .init(name: "clip2type", id: 13, title: "Gõ ra từ Clipboard 2 (tiếp từ chỗ dừng)", def: Combo(key: kVK_ANSI_L, mods: cmdKey | shiftKey, char: "L")),
        .init(name: "clip2restart", id: 14, title: "Gõ lại Clipboard 2 từ đầu", def: Combo(key: kVK_ANSI_L, mods: cmdKey, char: "L")),
        .init(name: "translate", id: 7, title: "Dịch chữ đang bôi đen", def: Combo(key: kVK_ANSI_T, mods: cmdKey | shiftKey, char: "T")),
        .init(name: "ocr", id: 3, title: "Quét chữ trên màn hình", def: Combo(key: kVK_ANSI_R, mods: cmdKey | shiftKey, char: "R")),
        .init(name: "qr", id: 8, title: "Quét mã QR trên màn hình", def: Combo(key: kVK_ANSI_Q, mods: controlKey | optionKey, char: "Q")),
        .init(name: "color", id: 6, title: "Lấy màu trên màn hình", def: Combo(key: kVK_ANSI_C, mods: controlKey | optionKey, char: "C")),
        .init(name: "notes", id: 5, title: "Ghi chú nhanh", def: Combo(key: kVK_ANSI_N, mods: cmdKey | optionKey, char: "N")),
        .init(name: "eject", id: 10, title: "Tháo ổ cắm ngoài", def: Combo(key: kVK_ANSI_E, mods: cmdKey | shiftKey, char: "E")),
        .init(name: "move", id: 11, title: "Chuyển file sang ổ ngoài", def: Combo(key: kVK_ANSI_M, mods: cmdKey | shiftKey, char: "M")),
        .init(name: "monitor", id: 2, title: "Bảng theo dõi CPU / RAM", def: Combo(key: kVK_ANSI_H, mods: cmdKey | shiftKey, char: "H")),
        .init(name: "timer", id: 9, title: "Hẹn giờ / bấm giờ", def: Combo(key: kVK_ANSI_H, mods: controlKey | optionKey, char: "H")),
        .init(name: "quit", id: 4, title: "Chặn ⌘Q bấm nhầm", def: Combo(key: kVK_ANSI_Q, mods: cmdKey, char: "Q"), editable: false),
    ]
    private static var actions: [String: () -> Void] = [:]
    private static var menuItems: [(item: NSMenuItem, base: String, name: String)] = []

    static func def(_ name: String) -> ShortcutDef? { all.first { $0.name == name } }
    private static func key(_ name: String) -> String { "shortcut." + name }

    /// Tổ hợp đang dùng; nil = đã tắt
    static func combo(_ name: String) -> Combo? {
        guard let d = def(name) else { return nil }
        guard let data = UserDefaults.standard.data(forKey: key(name)) else { return d.def }
        if data.isEmpty { return nil }
        return (try? JSONDecoder().decode(Combo.self, from: data)) ?? d.def
    }
    static func label(_ name: String) -> String { combo(name)?.label ?? "Đã tắt" }
    static func isDefault(_ name: String) -> Bool { UserDefaults.standard.object(forKey: key(name)) == nil }

    /// Gắn hành động cho phím tắt và đăng ký luôn
    static func bind(_ name: String, _ action: @escaping () -> Void) {
        actions[name] = action
        apply(name)
    }
    @discardableResult
    private static func apply(_ name: String) -> Bool {
        guard let d = def(name), let action = actions[name] else { return true }
        HotKey.unregister(id: d.id)
        guard let c = combo(name) else { return true }
        return HotKey.register(id: d.id, keyCode: c.key, modifiers: c.mods, action: action)
    }

    /// Phím tắt khác của ClipStack đang dùng tổ hợp này
    static func owner(of c: Combo, except name: String) -> ShortcutDef? {
        all.first { $0.name != name && combo($0.name).map { $0.key == c.key && $0.mods == c.mods } == true }
    }

    /// Đổi phím; trả về lỗi để hiện cho người dùng (nil = thành công). c = nil để tắt, reset = về mặc định.
    static func set(_ name: String, _ c: Combo?, reset: Bool = false) -> String? {
        guard let d = def(name), d.editable else { return "Phím này không đổi được" }
        if let c {
            if c.mods & (cmdKey | optionKey | controlKey) == 0 { return "Cần có ít nhất ⌘, ⌥ hoặc ⌃" }
            let isDef = d.def.key == c.key && d.def.mods == c.mods
            if c.mods == cmdKey && !isDef { return "⌘ + một phím thường trùng phím của các app (⌘C, ⌘V…). Thêm ⇧, ⌥ hoặc ⌃" }
            if let o = owner(of: c, except: name) { return "\(c.label) đang dùng cho «\(o.title)»" }
        }
        let ud = UserDefaults.standard
        let old = ud.data(forKey: key(name))
        if reset { ud.removeObject(forKey: key(name)) }
        else if let c { ud.set(try? JSONEncoder().encode(c), forKey: key(name)) }
        else { ud.set(Data(), forKey: key(name)) }
        if !apply(name) {
            // macOS / app khác đang giữ tổ hợp này → trả lại như cũ
            if let old { ud.set(old, forKey: key(name)) } else { ud.removeObject(forKey: key(name)) }
            apply(name)
            return "\(c?.label ?? "Tổ hợp này") đang bị macOS hoặc app khác giữ"
        }
        appLog("phím tắt \(name) → \(label(name))")
        refreshMenus()
        NotificationCenter.default.post(name: .shortcutsChanged, object: nil)
        return nil
    }

    /// Tạm nhả mọi phím tắt (khi đang ghi phím mới, để bấm tổ hợp cũ không chạy chức năng)
    static func pause(_ on: Bool) {
        for d in all where actions[d.name] != nil {
            if on { HotKey.unregister(id: d.id) } else { apply(d.name) }
        }
    }

    /// Mục menu có phím tắt: chữ tự đổi theo phím đang dùng
    static func tag(_ item: NSMenuItem, _ name: String) {
        menuItems.append((item, item.title, name))
        item.title = menuTitle(item.title, name)
    }
    private static func menuTitle(_ base: String, _ name: String) -> String {
        combo(name).map { "\(base)  (\($0.label))" } ?? base
    }
    private static func refreshMenus() { for m in menuItems { m.item.title = menuTitle(m.base, m.name) } }
}

// MARK: - Phím tắt toàn cục (Carbon)

enum HotKey {
    private static var handlers: [UInt32: () -> Void] = [:]
    private static var refs: [UInt32: EventHotKeyRef] = [:]
    private static var installed = false

    @discardableResult
    static func register(id: UInt32, keyCode: Int, modifiers: Int, action: @escaping () -> Void) -> Bool {
        if !installed {
            installed = true
            var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
            InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
                var hk = EventHotKeyID()
                GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                  nil, MemoryLayout<EventHotKeyID>.size, nil, &hk)
                let id = hk.id
                DispatchQueue.main.async { HotKey.handlers[id]?() }
                return noErr
            }, 1, &spec, nil, nil)
        }
        unregister(id: id)
        handlers[id] = action
        var ref: EventHotKeyRef?
        let hid = EventHotKeyID(signature: OSType(0x434C_5053), id: id)
        let st = RegisterEventHotKey(UInt32(keyCode), UInt32(modifiers), hid, GetApplicationEventTarget(), 0, &ref)
        if st == noErr, let ref { refs[id] = ref; return true }
        appLog("không đăng ký được phím tắt id \(id): \(st)")
        return false
    }

    static func unregister(id: UInt32) {
        if let r = refs.removeValue(forKey: id) { UnregisterEventHotKey(r) }
    }
}
