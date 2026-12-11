// Ghi chú nhanh: chỉ chữ thường, nhiều ghi chú, tự lưu.
// Mỗi ghi chú là một file .txt trong ~/Library/Application Support/ClipStack/notes (mở bằng app nào cũng đọc được).

import AppKit
import SwiftUI

struct Note: Identifiable, Equatable {
    let id: String          // tên file (không có .txt)
    var text: String
    var modified: Date

    var title: String {
        let first = text.split(separator: "\n", omittingEmptySubsequences: true).first
            .map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
        return first.isEmpty ? "Ghi chú mới" : String(first.prefix(60))
    }
    var preview: String {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: true)
        return lines.dropFirst().first.map { String($0.prefix(80)) } ?? ""
    }
}

final class NotesStore: ObservableObject {
    @Published private(set) var notes: [Note] = []
    @Published var selectedID: String?
    @Published var query = ""
    let dir: URL
    private var pendingSaves: [String: DispatchWorkItem] = [:]

    init() {
        dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ClipStack/notes")
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        load()
    }

    var filtered: [Note] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? notes : notes.filter { $0.text.localizedCaseInsensitiveContains(q) }
    }

    private func url(_ id: String) -> URL { dir.appendingPathComponent(id + ".txt") }

    private func load() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        notes = files.filter { $0.pathExtension == "txt" }.compactMap { u in
            guard let text = try? String(contentsOf: u, encoding: .utf8) else { return nil }
            let date = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date()
            return Note(id: u.deletingPathExtension().lastPathComponent, text: text, modified: date)
        }
        .sorted { $0.modified > $1.modified }
        selectedID = notes.first?.id
    }

    func text(of id: String?) -> String { notes.first { $0.id == id }?.text ?? "" }

    func update(_ id: String, text: String) {
        guard let i = notes.firstIndex(where: { $0.id == id }), notes[i].text != text else { return }
        var n = notes.remove(at: i)
        n.text = text
        n.modified = Date()
        notes.insert(n, at: 0)   // ghi chú vừa sửa lên đầu
        scheduleSave(n)
    }

    private func scheduleSave(_ n: Note) {
        pendingSaves[n.id]?.cancel()
        let w = DispatchWorkItem { [weak self] in
            guard let self else { return }
            try? n.text.write(to: self.url(n.id), atomically: true, encoding: .utf8)
            self.pendingSaves[n.id] = nil
        }
        pendingSaves[n.id] = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }

    func flush() { pendingSaves.values.forEach { $0.perform() }; pendingSaves.removeAll() }

    @discardableResult
    func create() -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd_HHmmss"
        let id = f.string(from: Date()) + "_" + UUID().uuidString.prefix(4)
        notes.insert(Note(id: id, text: "", modified: Date()), at: 0)
        selectedID = id
        query = ""
        removeEmpty()   // bỏ ghi chú trống cũ (nếu có)
        return id
    }

    /// Xoá = chuyển file vào Thùng rác của macOS (lấy lại được)
    func delete(_ id: String) {
        pendingSaves[id]?.cancel()
        pendingSaves[id] = nil
        if FileManager.default.fileExists(atPath: url(id).path) {
            try? FileManager.default.trashItem(at: url(id), resultingItemURL: nil)
        }
        let idx = notes.firstIndex { $0.id == id } ?? 0
        notes.removeAll { $0.id == id }
        if selectedID == id { selectedID = notes.indices.contains(idx) ? notes[idx].id : notes.last?.id }
    }

    /// Bỏ các ghi chú trống (tạo ra mà không gõ gì)
    func removeEmpty() {
        for n in notes where n.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && n.id != selectedID {
            delete(n.id)
        }
    }
}

// MARK: - Giao diện

struct NotesView: View {
    @ObservedObject var store: NotesStore
    @FocusState private var editorFocused: Bool
    @FocusState private var searchFocused: Bool
    let focusEditorToken: Int

    var body: some View {
        HStack(spacing: 0) {
            sidebar.frame(width: 220)
            Divider()
            editor
        }
        .frame(minWidth: 560, minHeight: 360)
        .onChange(of: focusEditorToken) { _, _ in editorFocused = true }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 11))
                TextField("Tìm…", text: $store.query)
                    .textFieldStyle(.plain).font(.system(size: 12))
                    .focused($searchFocused)
                Button { store.create(); editorFocused = true } label: {
                    Image(systemName: "square.and.pencil")
                }
                .buttonStyle(.plain)
                .help("Ghi chú mới (⌘N)")
                Button { if let id = store.selectedID { store.delete(id) } } label: {
                    Image(systemName: "trash")
                }
                .buttonStyle(.plain)
                .disabled(store.selectedID == nil)
                .help("Xoá ghi chú đang mở (vào Thùng rác)")
            }
            .padding(.horizontal, 10).padding(.top, 34).padding(.bottom, 8)
            Divider()
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.filtered) { n in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.title).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                            HStack(spacing: 6) {
                                Text(n.modified, format: .dateTime.day().month().hour().minute())
                                    .font(.system(size: 10)).foregroundStyle(.secondary)
                                Text(n.preview).font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(RoundedRectangle(cornerRadius: 6)
                            .fill(n.id == store.selectedID ? Color.accentColor.opacity(0.25) : .clear))
                        .contentShape(Rectangle())
                        .onTapGesture {
                            store.selectedID = n.id
                            store.removeEmpty()
                        }
                        .contextMenu {
                            Button("Chép nội dung") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(n.text, forType: .string)
                            }
                            Button("Xoá (vào Thùng rác)") { store.delete(n.id) }
                        }
                    }
                }
                .padding(6)
            }
            Divider()
            Text("\(store.notes.count) ghi chú · ⌘N mới · esc ẩn · tự lưu")
                .font(.system(size: 10)).foregroundStyle(.secondary).padding(6)
        }
        .background(VisualEffect())
    }

    private var editor: some View {
        Group {
            if let id = store.selectedID {
                TextEditor(text: Binding(get: { store.text(of: id) },
                                         set: { store.update(id, text: $0) }))
                    .font(.system(size: 14))
                    .scrollContentBackground(.hidden)
                    .padding(.horizontal, 12).padding(.top, 30).padding(.bottom, 8)
                    .focused($editorFocused)
            } else {
                VStack(spacing: 10) {
                    Text("Chưa có ghi chú").foregroundStyle(.secondary)
                    Button("Tạo ghi chú mới") { store.create(); editorFocused = true }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
    }
}

// MARK: - Cửa sổ

final class NotesController: NSObject, NSWindowDelegate {
    let store = NotesStore()
    private var window: NSWindow!
    private var host: NSHostingController<NotesView>!
    private var token = 0
    private var prevApp: NSRunningApplication?
    private var keyMonitor: Any?

    override init() {
        super.init()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 760, height: 480),
                         styleMask: [.titled, .closable, .resizable, .miniaturizable, .fullSizeContentView],
                         backing: .buffered, defer: false)
        w.title = "Ghi chú"
        w.titlebarAppearsTransparent = true
        w.titleVisibility = .hidden
        w.isReleasedWhenClosed = false
        w.delegate = self
        host = NSHostingController(rootView: NotesView(store: store, focusEditorToken: 0))
        host.sizingOptions = []
        w.contentViewController = host
        w.setContentSize(NSSize(width: 760, height: 480))
        // Lần đầu: giữa màn hình. Sau đó nhớ vị trí, kích thước lần trước
        if !w.setFrameUsingName("ClipStackNotes") { w.center() }
        w.setFrameAutosaveName("ClipStackNotes")
        window = w

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            guard let self, e.window === self.window else { return e }
            let cmd = e.modifierFlags.contains(.command)
            if e.keyCode == 53 { self.hide(); return nil }                                    // esc
            if cmd && e.charactersIgnoringModifiers == "n" { self.newNote(); return nil }     // ⌘N
            return e
        }
    }

    func toggle() {
        if window.isVisible && window.isKeyWindow { hide() } else { show() }
    }

    func show() {
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != Bundle.main.bundleIdentifier { prevApp = front }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        focusEditor()
    }

    func hide() {
        store.flush()
        store.removeEmpty()
        window.orderOut(nil)
        prevApp?.activate()
    }

    private func newNote() { store.create(); focusEditor() }

    private func focusEditor() {
        token += 1
        host.rootView = NotesView(store: store, focusEditorToken: token)
    }

    func windowWillClose(_ notification: Notification) { store.flush(); store.removeEmpty() }
    func windowDidResignKey(_ notification: Notification) { store.flush() }
}
