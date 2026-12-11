// Cửa sổ "Cấp quyền": hiện ở lần mở đầu tiên (và từ menu 📋 → Cấp quyền & cài đặt ban đầu…).
// Mỗi quyền một dòng: dùng cho việc gì, đã có chưa (tự cập nhật mỗi giây), nút cấp.
// macOS không cho app tự bật quyền: nút chỉ hiện hộp hỏi của macOS hoặc mở đúng trang trong Cài đặt.

import AppKit
import SwiftUI
import FinderSync
import ServiceManagement

enum PermState { case granted, missing, unknown }

struct PermItem: Identifiable {
    let id: String
    let icon: String
    let title: String
    let detail: String
    let required: Bool
    let check: () -> PermState
    let ask: () -> Void
}

enum Permissions {
    static func settings(_ pane: String) {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") { NSWorkspace.shared.open(u) }
    }

    /// Có quyền điều khiển Finder chưa (không hỏi người dùng)
    static func finderAutomation(ask: Bool) -> PermState {
        let target = NSAppleEventDescriptor(bundleIdentifier: "com.apple.finder")
        guard let desc = target.aeDesc else { return .unknown }
        let r = AEDeterminePermissionToAutomateTarget(desc, typeWildCard, typeWildCard, ask)
        switch r {
        case noErr: return .granted
        case OSStatus(errAEEventNotPermitted): return .missing
        default: return .unknown          // Finder chưa chạy / chưa từng hỏi
        }
    }

    /// Thử đọc thư mục: lần đầu macOS hiện hộp hỏi; trả về đọc được không
    static func canRead(_ path: String) -> Bool { (try? FileManager.default.contentsOfDirectory(atPath: path)) != nil }

    static func finderExtensionOn() -> PermState {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
        p.arguments = ["-m", "-i", "local.clipstack.fs.menu"]
        let pipe = Pipe(); p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return .unknown }
        let out = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        p.waitUntilExit()
        return out.contains("+") ? .granted : .missing
    }

    static let filesKey = "permFilesAsked"

    static var items: [PermItem] {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return [
            PermItem(id: "ax", icon: "hand.raised.fill", title: "Trợ năng",
                     detail: "Tự dán khi chọn trong lịch sử (\(Shortcuts.label("history"))), gõ tắt, xem trước cửa sổ trên Dock, ⌘Tab, Enter mở file trong Finder",
                     required: true,
                     check: { AXIsProcessTrusted() ? .granted : .missing },
                     ask: {
                         let o = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
                         if !AXIsProcessTrustedWithOptions(o) { settings("Privacy_Accessibility") }
                     }),
            PermItem(id: "screen", icon: "rectangle.dashed.badge.record", title: "Ghi màn hình",
                     detail: "Quét chữ (\(Shortcuts.label("ocr"))) và QR trên màn hình, ảnh xem trước cửa sổ. Không ghi hình, không gửi đi đâu",
                     required: false,
                     check: { CGPreflightScreenCaptureAccess() ? .granted : .missing },
                     ask: { if !CGRequestScreenCaptureAccess() { settings("Privacy_ScreenCapture") } }),
            PermItem(id: "finderext", icon: "contextualmenu.and.cursorarrow", title: "Menu chuột phải trong Finder",
                     detail: "Nén / giải nén, PDF ↔ Word, sửa PDF, chuyển ảnh, tạo file mới… (bật “ClipStack Finder”)",
                     required: false,
                     check: { finderExtensionOn() },
                     ask: { FIFinderSyncController.showExtensionManagementInterface() }),
            PermItem(id: "automation", icon: "folder.badge.gearshape", title: "Điều khiển Finder",
                     detail: "Biết mục bạn đang chọn trong Finder để chuyển sang ổ cắm ngoài (\(Shortcuts.label("move")))",
                     required: false,
                     check: { finderAutomation(ask: false) },
                     ask: {
                         DispatchQueue.global().async {
                             if finderAutomation(ask: true) == .missing { DispatchQueue.main.async { settings("Privacy_Automation") } }
                         }
                     }),
            PermItem(id: "files", icon: "externaldrive.fill", title: "Tệp và thư mục, ổ đĩa di động",
                     detail: "Chuyển file từ Tải về / Màn hình nền / Tài liệu sang ổ cắm ngoài, Eject khi ghi xong",
                     required: false,
                     check: {
                         guard UserDefaults.standard.bool(forKey: filesKey) else { return .unknown }   // chưa hỏi thì chưa đọc (đọc = macOS hỏi)
                         let dirs = ["Downloads", "Desktop", "Documents"].map { home + "/" + $0 } + ExternalDrive.all().map(\.url.path)
                         return dirs.allSatisfy(canRead) ? .granted : .missing
                     },
                     ask: {
                         UserDefaults.standard.set(true, forKey: filesKey)
                         DispatchQueue.global().async {
                             // đọc từng chỗ: macOS hiện hộp hỏi cho từng thư mục / ổ (chỉ lần đầu)
                             let dirs = ["Downloads", "Desktop", "Documents"].map { home + "/" + $0 } + ExternalDrive.all().map(\.url.path)
                             if !dirs.map(canRead).allSatisfy({ $0 }) { DispatchQueue.main.async { settings("Privacy_FilesAndFolders") } }
                         }
                     }),
        ]
    }
}

final class PermissionsModel: ObservableObject {
    @Published var states: [String: PermState] = [:]
    @Published var loginOn = SMAppService.mainApp.status == .enabled
    let items = Permissions.items
    private var timer: Timer?

    func start() {
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
    }
    func stop() { timer?.invalidate(); timer = nil }

    func refresh() {
        let items = self.items
        DispatchQueue.global(qos: .userInitiated).async {
            var s: [String: PermState] = [:]
            for i in items { s[i.id] = i.check() }
            DispatchQueue.main.async {
                if s != self.states { self.states = s }
                self.loginOn = SMAppService.mainApp.status == .enabled
            }
        }
    }

    func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled { try SMAppService.mainApp.unregister() }
            else { try SMAppService.mainApp.register() }
        } catch { appLog("mở cùng máy: \(error.localizedDescription)") }
        loginOn = SMAppService.mainApp.status == .enabled
    }
}

struct PermissionsView: View {
    @ObservedObject var m: PermissionsModel
    let done: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Chào mừng đến với ClipStack").font(.system(size: 20, weight: .bold))
                    Text("macOS bắt từng app phải xin phép trước khi dùng các chức năng dưới đây. Bấm “Cấp quyền” ở từng dòng, macOS sẽ hỏi hoặc mở đúng trang Cài đặt để bạn bật ClipStack.")
                        .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(spacing: 0) {
                ForEach(m.items) { i in
                    row(i)
                    if i.id != m.items.last?.id { Divider().padding(.leading, 48) }
                }
            }
            .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.05)))

            Toggle(isOn: Binding(get: { m.loginOn }, set: { _ in m.toggleLogin() })) {
                Text("Mở ClipStack cùng máy khi đăng nhập").font(.system(size: 12))
            }
            .toggleStyle(.switch).controlSize(.small)

            HStack {
                Text("Mở lại cửa sổ này: menu 📋 → Cấp quyền & cài đặt ban đầu…")
                    .font(.system(size: 11)).foregroundStyle(.secondary)
                Spacer()
                Button("Xong", action: done).keyboardShortcut(.defaultAction).controlSize(.large)
            }
        }
        .padding(22)
        .frame(width: 600)
    }

    @ViewBuilder private func row(_ i: PermItem) -> some View {
        let st = m.states[i.id] ?? .unknown
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: i.icon).font(.system(size: 17)).foregroundStyle(Color.accentColor).frame(width: 24).padding(.top, 2)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(i.title).font(.system(size: 13, weight: .semibold))
                    if i.required {
                        Text("cần thiết").font(.system(size: 9, weight: .semibold)).padding(.horizontal, 5).padding(.vertical, 1)
                            .background(Capsule().fill(Color.orange.opacity(0.2))).foregroundStyle(.orange)
                    }
                }
                Text(i.detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 10)
            if st == .granted {
                Label("Đã cấp", systemImage: "checkmark.circle.fill").font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.green).frame(minWidth: 96, alignment: .trailing).padding(.top, 2)
            } else {
                Button("Cấp quyền") { i.ask(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { m.refresh() } }
                    .controlSize(.regular).frame(minWidth: 96, alignment: .trailing)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 11)
    }
}

final class PermissionsWindow: NSObject, NSWindowDelegate {
    static let shared = PermissionsWindow()
    private var window: NSWindow?
    private let model = PermissionsModel()
    static let seenKey = "permissionsShown"

    /// Lần đầu mở app thì hiện
    static func showIfFirstRun() {
        guard !UserDefaults.standard.bool(forKey: seenKey) else { return }
        UserDefaults.standard.set(true, forKey: seenKey)
        shared.show()
    }

    func show() {
        if window == nil {
            let h = NSHostingView(rootView: PermissionsView(m: model, done: { [weak self] in self?.window?.close(); GuideWindow.showIfFirstRun() }))
            let w = NSWindow(contentRect: NSRect(origin: .zero, size: h.fittingSize), styleMask: [.titled, .closable],
                             backing: .buffered, defer: false)
            w.title = "ClipStack · Cấp quyền"
            w.contentView = h
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.center()
            window = w
        }
        model.start()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ n: Notification) { model.stop() }
}
