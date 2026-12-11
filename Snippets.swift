// Gõ tắt: gõ ";mail" ở bất kỳ đâu → tự thay bằng nội dung đã đặt.
// Không nhận phím trong ô mật khẩu (macOS tự chặn). Danh sách lưu ở ~/Library/Application Support/ClipStack/snippets.json

import AppKit
import SwiftUI
import Carbon.HIToolbox

struct Snippet: Codable, Identifiable, Hashable {
    var id = UUID()
    var trigger: String
    var text: String
}

final class SnippetStore: ObservableObject {
    @Published var items: [Snippet] = [] { didSet { save() } }
    private let file = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("ClipStack/snippets.json")

    init() {
        if let d = try? Data(contentsOf: file), let v = try? JSONDecoder().decode([Snippet].self, from: d) {
            items = v
        } else {
            items = [
                Snippet(trigger: ";date", text: "{date}"),
                Snippet(trigger: ";time", text: "{time}"),
                Snippet(trigger: ";cam", text: "Cảm ơn bạn nhiều nhé!"),
            ]
        }
    }

    private func save() {
        if let d = try? JSONEncoder().encode(items) { try? d.write(to: file, options: .atomic) }
    }

    static func render(_ s: String) -> String {
        let df = DateFormatter()
        df.dateFormat = "dd/MM/yyyy"
        let tf = DateFormatter()
        tf.dateFormat = "HH:mm"
        let now = Date()
        return s.replacingOccurrences(of: "{date}", with: df.string(from: now))
                .replacingOccurrences(of: "{time}", with: tf.string(from: now))
    }
}

final class Expander {
    let store = SnippetStore()
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "snippetsOn") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "snippetsOn"); buffer = "" }
    }
    private var buffer = ""
    private var busyUntil = Date.distantPast
    private var monitors: [Any] = []

    func start() {
        // Cần quyền Trợ năng (đã có cho tính năng tự dán) để thấy phím gõ ở app khác
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.keyDown], handler: { [weak self] in self?.key($0) }) {
            monitors.append(m)
        }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown],
                                                     handler: { [weak self] _ in self?.buffer = "" }) {
            monitors.append(m)
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                          object: nil, queue: .main) { [weak self] _ in self?.buffer = "" }
    }

    private func key(_ e: NSEvent) {
        guard enabled, Date() > busyUntil else { return }
        let mods = e.modifierFlags.intersection([.command, .control])
        if !mods.isEmpty { buffer = ""; return }
        switch Int(e.keyCode) {
        case kVK_Delete:
            if !buffer.isEmpty { buffer.removeLast() }
            return
        case kVK_Return, kVK_Tab, kVK_Escape, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow,
             kVK_ANSI_KeypadEnter, kVK_ForwardDelete, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown:
            buffer = ""
            return
        default: break
        }
        guard let chars = e.characters, !chars.isEmpty else { return }
        buffer += chars
        if buffer.count > 40 { buffer = String(buffer.suffix(40)) }
        // Chỉ nhận từ gõ tắt từ 2 ký tự trở lên; từ dài hơn được ưu tiên (";date" thắng ";d")
        let match = store.items
            .filter { $0.trigger.count >= 2 && buffer.hasSuffix($0.trigger) }
            .max { $0.trigger.count < $1.trigger.count }
        if let s = match {
            expand(s)
        }
    }

    private func expand(_ s: Snippet) {
        guard AXIsProcessTrusted() else { return }
        buffer = ""
        busyUntil = Date().addingTimeInterval(1)
        let text = SnippetStore.render(s.text)
        let count = s.trigger.count
        // Đợi phím cuối của từ gõ tắt được app nhận xong rồi mới xoá
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            for _ in 0..<count { sendKey(kVK_Delete, flags: []) }
            // Dán qua clipboard (giữ đúng tiếng Việt, xuống dòng), rồi trả clipboard như cũ
            let pb = NSPasteboard.general
            let old = pb.string(forType: .string)
            ClipStore.ignoreUntil = Date().addingTimeInterval(1)
            pb.clearContents()
            pb.setString(text, forType: .string)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                sendKey(kVK_ANSI_V, flags: .maskCommand)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    pb.clearContents()
                    if let old { pb.setString(old, forType: .string) }
                }
            }
        }
        appLog("snippet \(s.trigger)")
    }
}

// MARK: - Cửa sổ sửa gõ tắt

struct SnippetsView: View {
    @ObservedObject var store: SnippetStore
    @State private var enabled: Bool
    let setEnabled: (Bool) -> Void

    init(store: SnippetStore, enabled: Bool, setEnabled: @escaping (Bool) -> Void) {
        self.store = store
        self.setEnabled = setEnabled
        _enabled = State(initialValue: enabled)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Toggle("Bật gõ tắt", isOn: $enabled).onChange(of: enabled) { _, v in setEnabled(v) }
                Spacer()
                Button {
                    store.items.append(Snippet(trigger: ";", text: ""))
                } label: { Label("Thêm", systemImage: "plus") }
            }
            Text("Gõ từ bên trái ở bất kỳ đâu sẽ được thay bằng nội dung bên phải. Dùng {date} cho ngày, {time} cho giờ. Nên bắt đầu bằng dấu ; để không bị thay nhầm khi gõ bình thường.")
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($store.items) { $s in
                        HStack(alignment: .top, spacing: 8) {
                            TextField("Gõ tắt", text: $s.trigger)
                                .font(.system(size: 13, design: .monospaced))
                                .frame(width: 110)
                            TextField("Nội dung thay thế", text: $s.text, axis: .vertical)
                                .lineLimit(1...5)
                            Button {
                                store.items.removeAll { $0.id == s.id }
                            } label: { Image(systemName: "trash") }
                            .buttonStyle(.plain).foregroundStyle(.secondary)
                            .help("Xoá")
                        }
                        .textFieldStyle(.roundedBorder)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .padding(16)
        .frame(minWidth: 520, minHeight: 340)
    }
}

final class SnippetsWindow {
    private var window: NSWindow?
    let expander: Expander
    init(expander: Expander) { self.expander = expander }

    func show() {
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 420),
                             styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
            w.title = "Gõ tắt"
            w.isReleasedWhenClosed = false
            let host = NSHostingController(rootView: SnippetsView(store: expander.store, enabled: expander.enabled) {
                [weak self] v in self?.expander.enabled = v
            })
            host.sizingOptions = []
            w.contentViewController = host
            w.setContentSize(NSSize(width: 560, height: 420))
            w.center()
            window = w
        }
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }
}
