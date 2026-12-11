// Giữ máy thức (thay Amphetamine): báo macOS đừng cho máy / màn hình ngủ trong một khoảng thời gian.
// Dùng đúng cơ chế IOPMAssertion của macOS (giống lệnh `caffeinate`), không tốn CPU.

import AppKit
import IOKit.pwr_mgt

final class KeepAwake: NSObject, NSMenuDelegate {
    private var assertion: IOPMAssertionID = 0
    private(set) var active = false
    private(set) var until: Date?          // nil khi đang bật = giữ cho đến khi tắt
    private var timer: Timer?
    private var cupItem: NSStatusItem?

    /// true: giữ cả màn hình sáng. false: màn hình được tắt nhưng máy vẫn chạy (tải file, build…)
    var keepDisplay: Bool {
        // khóa mới "awakeScreen": bỏ lựa chọn cũ (màn hình tự tắt sau 1 phút nên tưởng là không chạy)
        get { UserDefaults.standard.object(forKey: "awakeScreen") as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: "awakeScreen")
            if active { start(until: until) }   // áp dụng ngay, giữ nguyên thời gian còn lại
        }
    }

    func start(minutes: Int?) {
        start(until: minutes.map { Date().addingTimeInterval(Double($0) * 60) })
    }

    private func start(until end: Date?) {
        releaseAssertion()
        let type = keepDisplay ? kIOPMAssertionTypePreventUserIdleDisplaySleep
                               : kIOPMAssertionTypePreventUserIdleSystemSleep
        let r = IOPMAssertionCreateWithName(type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                            "ClipStack - keep awake" as CFString, &assertion)
        guard r == kIOReturnSuccess else { appLog("keepAwake lỗi \(r)"); return }
        active = true
        until = end
        timer?.invalidate()
        if let end {
            timer = Timer.scheduledTimer(withTimeInterval: max(1, end.timeIntervalSinceNow), repeats: false) { [weak self] _ in
                self?.stop()
                HUD.shared.show("☕️ Hết giờ giữ máy thức", for: 2)
            }
        }
        showCup()
        appLog("keepAwake bật: \(remainingText), màn hình sáng=\(keepDisplay)")
    }

    func stop() {
        releaseAssertion()
        active = false
        until = nil
        timer?.invalidate()
        timer = nil
        if let c = cupItem { NSStatusBar.system.removeStatusItem(c) }
        cupItem = nil
    }

    private func releaseAssertion() {
        if active { IOPMAssertionRelease(assertion) }
    }

    var remainingText: String {
        guard active else { return "Đang tắt" }
        guard let until else { return "cho đến khi tắt" }
        let mins = max(1, Int(ceil(until.timeIntervalSinceNow / 60)))
        return mins >= 60 ? "còn \(mins / 60) giờ \(mins % 60) phút" : "còn \(mins) phút"
    }

    // MARK: Biểu tượng tách cà phê trên thanh menu khi đang bật (bấm để tắt nhanh)

    private func showCup() {
        if cupItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.button?.image = NSImage(systemSymbolName: "cup.and.saucer.fill", accessibilityDescription: "Giữ máy thức")
            let menu = NSMenu()
            menu.delegate = self
            item.menu = menu
            cupItem = item
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let info = NSMenuItem(title: "☕️ Giữ máy thức: \(remainingText)", action: nil, keyEquivalent: "")
        info.isEnabled = false
        menu.addItem(info)
        let disp = NSMenuItem(title: keepDisplay ? "Màn hình luôn sáng" : "Màn hình được tắt, máy vẫn chạy",
                              action: nil, keyEquivalent: "")
        disp.isEnabled = false
        menu.addItem(disp)
        menu.addItem(.separator())
        let off = NSMenuItem(title: "Tắt giữ máy thức", action: #selector(stopFromMenu), keyEquivalent: "")
        off.target = self
        menu.addItem(off)
    }

    @objc private func stopFromMenu() { stop() }

    // MARK: Menu con trong menu 📋

    static let choices: [(String, Int?)] = [("15 phút", 15), ("30 phút", 30), ("1 giờ", 60),
                                            ("2 giờ", 120), ("5 giờ", 300), ("Cho đến khi tắt", nil)]

    func fill(_ m: NSMenu) {
        m.removeAllItems()
        let off = NSMenuItem(title: "Tắt", action: #selector(stopFromMenu), keyEquivalent: "")
        off.target = self
        off.state = active ? .off : .on
        m.addItem(off)
        m.addItem(.separator())
        for (title, mins) in Self.choices {
            let it = NSMenuItem(title: title, action: #selector(pick(_:)), keyEquivalent: "")
            it.target = self
            it.tag = mins ?? -1
            m.addItem(it)
        }
        m.addItem(.separator())
        let disp = NSMenuItem(title: "Giữ cả màn hình sáng (không khóa máy)", action: #selector(toggleDisplay), keyEquivalent: "")
        disp.target = self
        disp.state = keepDisplay ? .on : .off
        m.addItem(disp)
        let note = NSMenuItem(title: "Gập nắp máy thì máy vẫn ngủ (trừ khi cắm màn hình ngoài)", action: nil, keyEquivalent: "")
        note.isEnabled = false
        m.addItem(note)
    }

    @objc private func pick(_ sender: NSMenuItem) {
        start(minutes: sender.tag < 0 ? nil : sender.tag)
        HUD.shared.show("☕️ Giữ máy thức: \(remainingText)", for: 1.5)
    }

    @objc private func toggleDisplay() { keepDisplay.toggle() }
}

/// Menu con "Giữ máy thức" trong menu 📋, tự làm mới mỗi lần mở
final class KeepAwakeSubmenu: NSMenu, NSMenuDelegate {
    let awake: KeepAwake
    init(awake: KeepAwake) {
        self.awake = awake
        super.init(title: "Giữ máy thức")
        delegate = self
    }
    required init(coder: NSCoder) { fatalError() }
    func menuNeedsUpdate(_ menu: NSMenu) { awake.fill(menu) }
}
