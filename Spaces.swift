// Chặn ⌘Q bấm nhầm: bấm ⌘Q hai lần trong 1,5 giây mới thoát app.

import AppKit
import SwiftUI
import Carbon.HIToolbox

func sendKey(_ code: Int, flags: CGEventFlags) {
    let src = CGEventSource(stateID: .combinedSessionState)
    let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: true)
    let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(code), keyDown: false)
    down?.flags = flags
    up?.flags = flags
    down?.post(tap: .cgSessionEventTap)
    up?.post(tap: .cgSessionEventTap)
}

// MARK: - Thông báo nhỏ giữa màn hình (HUD)

final class HUD {
    static let shared = HUD()
    private let panel: NSPanel
    private let host: NSHostingController<HUDView>
    private var hideWork: DispatchWorkItem?

    struct HUDView: View {
        var text: String
        var color: NSColor? = nil
        var body: some View {
            HStack(spacing: 12) {
                if let c = color {
                    RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: c))
                        .frame(width: 28, height: 28)
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.primary.opacity(0.25)))
                }
                Text(text).font(.system(size: 15, weight: .semibold)).monospacedDigit()
            }
                .padding(.horizontal, 22).padding(.vertical, 14)
                .background(VisualEffect())
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.12)))
                .fixedSize()
        }
    }

    private init() {
        panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        host = NSHostingController(rootView: HUDView(text: ""))
        host.sizingOptions = []
        panel.contentView = host.view
    }

    func show(_ text: String, color: NSColor? = nil, for seconds: Double = 1.5) {
        host.rootView = HUDView(text: text, color: color)
        let size = host.sizeThatFits(in: NSSize(width: 2000, height: 2000))
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.minY + f.height * 0.22,
                                  width: size.width, height: size.height), display: true)
        }
        panel.orderFrontRegardless()
        hideWork?.cancel()
        let w = DispatchWorkItem { [weak self] in self?.panel.orderOut(nil) }
        hideWork = w
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: w)
    }

    func hide() { hideWork?.cancel(); panel.orderOut(nil) }
}

// MARK: - Chặn ⌘Q nhầm

final class QuitGuard {
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "quitGuard") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "quitGuard") }
    }
    private var lastPress: Date?
    private var lastPid: pid_t?

    /// Được gọi mỗi lần bấm ⌘Q (ClipStack giữ phím ⌘Q cho mọi app)
    func pressed() {
        guard let app = NSWorkspace.shared.frontmostApplication,
              app.bundleIdentifier != Bundle.main.bundleIdentifier else { return }
        if app.bundleIdentifier == "com.apple.finder" { return }   // Finder vốn không thoát bằng ⌘Q

        let now = Date()
        if !enabled || (lastPid == app.processIdentifier && now.timeIntervalSince(lastPress ?? .distantPast) < 1.5) {
            lastPress = nil
            HUD.shared.hide()
            app.terminate()   // như bấm Thoát trong menu: app vẫn hỏi lưu nếu có gì chưa lưu
            return
        }
        lastPress = now
        lastPid = app.processIdentifier
        HUD.shared.show("Nhấn ⌘Q lần nữa để thoát \(app.localizedName ?? "ứng dụng")")
    }
}
