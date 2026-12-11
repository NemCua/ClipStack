// Sửa trang PDF: xóa, chèn (từ PDF / ảnh / trang trắng), xoay, nhân đôi, kéo đổi thứ tự, tách trang ra file mới,
// và sửa nội dung trang (thêm chữ, che trắng, tô màu). Mở từ chuột phải file PDF trong Finder hoặc menu 📋.
// Lưu đè: bản gốc được bỏ vào Thùng rác trước (lấy lại được).

import AppKit
import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// MARK: - Quản lý cửa sổ

enum PDFEditors {
    private static var open: [URL: PDFEditorWindow] = [:]

    static func open(_ url: URL) {
        let u = url.standardizedFileURL
        if let w = open[u] { w.front(); return }
        guard let doc = PDFDocument(url: u) else { HUD.shared.show("Không mở được file PDF này", for: 2); return }
        if doc.isLocked { HUD.shared.show("PDF có mật khẩu: mở khóa trong Preview trước rồi sửa", for: 2.5); return }
        let w = PDFEditorWindow(url: u, doc: doc) { open[u] = nil }
        open[u] = w
        w.front()
    }

    /// Menu 📋 → "Sửa trang PDF…"
    static func pickAndOpen() {
        NSApp.activate(ignoringOtherApps: true)
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf]
        p.allowsMultipleSelection = true
        p.message = "Chọn file PDF cần sửa trang"
        guard p.runModal() == .OK else { return }
        p.urls.forEach(open)
    }

    /// clipstack://pdf?p=/đường/dẫn.pdf (từ menu chuột phải Finder)
    static func handle(_ u: URL) {
        let items = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []
        for it in items where it.name == "p" { if let v = it.value { open(URL(fileURLWithPath: v)) } }
    }
}

final class PDFEditorWindow: NSObject, NSWindowDelegate {
    let model: PDFEditModel
    private let window: NSWindow
    private let onClosed: () -> Void
    private var contentEditor: PDFContentWindow?

    init(url: URL, doc: PDFDocument, onClosed: @escaping () -> Void) {
        model = PDFEditModel(url: url, doc: doc)
        self.onClosed = onClosed
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 680),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        window.title = url.lastPathComponent
        window.representedURL = url
        window.isReleasedWhenClosed = false
        window.minSize = NSSize(width: 960, height: 420)
        window.delegate = self
        model.openContentEditor = { [weak self] page in self?.editContent(page) }
        let host = NSHostingController(rootView: PDFEditorView(model: model))
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(NSSize(width: 1040, height: 680))
        window.center()
    }

    func front() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    private func editContent(_ page: PDFPage) {
        contentEditor?.close()
        model.snapshot()
        let e = PDFContentWindow(model: model, page: page, parent: window) { [weak self] in
            self?.contentEditor = nil
            self?.model.contentEdited()
        }
        contentEditor = e
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard model.dirty else { return true }
        let a = NSAlert()
        a.messageText = "Lưu thay đổi cho “\(model.url.lastPathComponent)”?"
        a.informativeText = "Bản gốc sẽ được bỏ vào Thùng rác, lấy lại được."
        a.addButton(withTitle: "Lưu")
        a.addButton(withTitle: "Hủy")
        a.addButton(withTitle: "Không lưu")
        switch a.runModal() {
        case .alertFirstButtonReturn: return model.save()
        case .alertThirdButtonReturn: return true
        default: return false
        }
    }

    func windowWillClose(_ notification: Notification) {
        contentEditor?.close()
        window.contentViewController = nil      // nhả ảnh trang + tài liệu ngay khi đóng
        onClosed()
    }
}

// MARK: - Dữ liệu

final class PDFEditModel: ObservableObject {
    let url: URL
    @Published private(set) var doc: PDFDocument
    @Published private(set) var version = 0               // tăng mỗi lần đổi trang → vẽ lại lưới
    @Published var selection = Set<ObjectIdentifier>()
    @Published var dirty = false
    @Published var status = ""
    private var anchor: Int?
    private var undoStack: [Data] = []
    private var thumbs: [ObjectIdentifier: (rot: Int, img: NSImage)] = [:]
    private var backedUp = false
    var openContentEditor: (PDFPage) -> Void = { _ in }

    init(url: URL, doc: PDFDocument) { self.url = url; self.doc = doc }

    var pages: [PDFPage] { (0..<doc.pageCount).compactMap { doc.page(at: $0) } }
    var canUndo: Bool { !undoStack.isEmpty }

    /// Chỉ số các trang đang chọn, tăng dần
    var selectedIndexes: [Int] {
        pages.enumerated().filter { selection.contains(ObjectIdentifier($0.element)) }.map(\.offset)
    }

    func thumbnail(_ p: PDFPage) -> NSImage {
        let id = ObjectIdentifier(p)
        if let t = thumbs[id], t.rot == p.rotation { return t.img }
        let img = p.thumbnail(of: NSSize(width: 280, height: 360), for: .cropBox)
        thumbs[id] = (p.rotation, img)
        return img
    }

    // MARK: Chọn trang

    func click(_ i: Int) {
        let p = pages
        guard p.indices.contains(i) else { return }
        let id = ObjectIdentifier(p[i])
        let f = NSEvent.modifierFlags
        if f.contains(.shift), let a = anchor, p.indices.contains(a) {
            selection = Set(p[min(a, i)...max(a, i)].map(ObjectIdentifier.init))
        } else if f.contains(.command) {
            if selection.contains(id) { selection.remove(id) } else { selection.insert(id) }
            anchor = i
        } else {
            selection = [id]
            anchor = i
        }
    }

    func selectAll() { selection = Set(pages.map(ObjectIdentifier.init)) }

    // MARK: Hoàn tác

    func snapshot() {
        guard let d = doc.dataRepresentation() else { return }
        undoStack.append(d)
        if undoStack.count > 20 { undoStack.removeFirst() }
    }

    func undo() {
        guard let d = undoStack.popLast(), let nd = PDFDocument(data: d) else { return }
        doc = nd
        selection = []
        thumbs = [:]
        changed("Đã hoàn tác")
    }

    private func changed(_ msg: String) {
        dirty = true
        status = msg
        version += 1
    }

    // MARK: Thao tác trang

    func deleteSelected() {
        let idx = selectedIndexes
        guard !idx.isEmpty else { return }
        guard idx.count < doc.pageCount else { status = "Phải giữ lại ít nhất 1 trang"; return }
        snapshot()
        for i in idx.reversed() { doc.removePage(at: i) }
        selection = []
        changed("Đã xóa \(idx.count) trang")
    }

    func rotate(_ deg: Int) {
        let idx = selectedIndexes
        guard !idx.isEmpty else { status = "Chọn trang cần xoay trước"; return }
        snapshot()
        for i in idx { if let p = doc.page(at: i) { p.rotation = (p.rotation + deg + 360) % 360 } }
        changed("Đã xoay \(idx.count) trang")
    }

    func duplicate() {
        let idx = selectedIndexes
        guard !idx.isEmpty else { status = "Chọn trang cần nhân đôi trước"; return }
        snapshot()
        var newSel = Set<ObjectIdentifier>()
        for i in idx.reversed() {
            if let c = doc.page(at: i)?.copy() as? PDFPage { doc.insert(c, at: i + 1); newSel.insert(ObjectIdentifier(c)) }
        }
        selection = newSel
        changed("Đã nhân đôi \(idx.count) trang")
    }

    /// Chỗ chèn: ngay sau trang chọn cuối cùng, chưa chọn thì cuối file
    var insertIndex: Int { (selectedIndexes.last.map { $0 + 1 }) ?? doc.pageCount }

    func insertBlank() {
        let at = insertIndex
        let ref = doc.page(at: max(0, min(at - 1, doc.pageCount - 1)))
        let box = ref?.bounds(for: .mediaBox) ?? NSRect(x: 0, y: 0, width: 595, height: 842)   // A4
        snapshot()
        let p = PDFPage()
        p.setBounds(box, for: .mediaBox)
        doc.insert(p, at: at)
        selection = [ObjectIdentifier(p)]
        changed("Đã chèn trang trắng ở vị trí \(at + 1)")
    }

    func pickAndInsert() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.pdf, .image]
        p.allowsMultipleSelection = true
        p.message = "Chọn file PDF hoặc ảnh để chèn vào sau trang đang chọn"
        guard p.runModal() == .OK else { return }
        insert(files: p.urls, at: insertIndex)
    }

    /// Chèn trang từ file PDF (mọi trang) hoặc ảnh (mỗi ảnh một trang)
    func insert(files: [URL], at index: Int) {
        var at = min(max(0, index), doc.pageCount)
        var added: [PDFPage] = []
        var skipped = 0
        var snap = false
        for f in files {
            var newPages: [PDFPage] = []
            if f.pathExtension.lowercased() == "pdf", let d = PDFDocument(url: f), !d.isLocked {
                newPages = (0..<d.pageCount).compactMap { d.page(at: $0)?.copy() as? PDFPage }
            } else if let img = NSImage(contentsOf: f), let p = PDFPage(image: img) {
                newPages = [p]
            }
            if newPages.isEmpty { skipped += 1; continue }
            if !snap { snapshot(); snap = true }
            for p in newPages { doc.insert(p, at: at); at += 1; added.append(p) }
        }
        guard !added.isEmpty else { status = "Không chèn được file nào (chỉ nhận PDF và ảnh)"; return }
        selection = Set(added.map(ObjectIdentifier.init))
        changed("Đã chèn \(added.count) trang" + (skipped > 0 ? " · bỏ qua \(skipped) file không đọc được" : ""))
    }

    /// Kéo trang đến trước trang `target` (target == số trang: xuống cuối)
    func move(from dragged: Int, to target: Int) {
        var idx = selectedIndexes
        if !idx.contains(dragged) { idx = [dragged] }
        guard !idx.isEmpty else { return }
        let moving = idx.compactMap { doc.page(at: $0) }
        let before = idx.filter { $0 < target }.count
        if idx == Array(target - before ..< target - before + idx.count) { return }   // không đổi chỗ
        snapshot()
        for i in idx.reversed() { doc.removePage(at: i) }
        var at = target - before
        for p in moving { doc.insert(p, at: at); at += 1 }
        selection = Set(moving.map(ObjectIdentifier.init))
        changed("Đã chuyển \(moving.count) trang")
    }

    func contentEdited() {
        for p in pages { thumbs[ObjectIdentifier(p)] = nil }
        changed("Đã sửa nội dung trang")
    }

    // MARK: Lưu

    /// Lưu đè file gốc. Lần đầu: chép bản gốc vào Thùng rác để lấy lại được.
    @discardableResult func save() -> Bool {
        let fm = FileManager.default
        if !backedUp {
            let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
            let base = url.deletingPathExtension().lastPathComponent
            let copy = tmp.appendingPathComponent("\(base) (bản trước khi sửa).pdf")
            do {
                try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
                try fm.copyItem(at: url, to: copy)
                try fm.trashItem(at: copy, resultingItemURL: nil)
                try? fm.removeItem(at: tmp)
                backedUp = true
            } catch {
                appLog("pdf backup lỗi: \(error)")
                let a = NSAlert()
                a.messageText = "Không cất được bản gốc vào Thùng rác"
                a.informativeText = "Vẫn lưu đè lên file gốc chứ? (Hoặc bấm Hủy rồi dùng “Lưu thành…”)"
                a.addButton(withTitle: "Hủy")
                a.addButton(withTitle: "Vẫn lưu đè")
                if a.runModal() != .alertSecondButtonReturn { return false }
            }
        }
        return write(to: url, msg: "Đã lưu · bản gốc nằm trong Thùng rác")
    }

    func saveAs() {
        let p = NSSavePanel()
        p.allowedContentTypes = [.pdf]
        p.directoryURL = url.deletingLastPathComponent()
        p.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + " (đã sửa).pdf"
        guard p.runModal() == .OK, let u = p.url else { return }
        _ = write(to: u, msg: "Đã lưu thành \(u.lastPathComponent)")
    }

    /// Ghi ra file tạm rồi thay vào, để lỡ lỗi giữa chừng không hỏng file
    private func write(to target: URL, msg: String) -> Bool {
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".pdf")
        guard doc.write(to: tmp) else { status = "Lưu không được"; return false }
        do {
            if FileManager.default.fileExists(atPath: target.path) {
                _ = try FileManager.default.replaceItemAt(target, withItemAt: tmp)
            } else {
                try FileManager.default.moveItem(at: tmp, to: target)
            }
        } catch {
            status = "Lưu không được: \(error.localizedDescription)"
            return false
        }
        if target == url { dirty = false }
        status = msg
        return true
    }

    /// Tách các trang đang chọn ra một file PDF mới
    func extract() {
        let idx = selectedIndexes
        guard !idx.isEmpty else { status = "Chọn trang cần tách trước"; return }
        let out = PDFDocument()
        for (n, i) in idx.enumerated() { if let c = doc.page(at: i)?.copy() as? PDFPage { out.insert(c, at: n) } }
        let p = NSSavePanel()
        p.allowedContentTypes = [.pdf]
        p.directoryURL = url.deletingLastPathComponent()
        let range = idx.count == 1 ? "trang \(idx[0] + 1)" : "\(idx.count) trang"
        p.nameFieldStringValue = url.deletingPathExtension().lastPathComponent + " (\(range)).pdf"
        guard p.runModal() == .OK, let u = p.url else { return }
        status = out.write(to: u) ? "Đã tách \(idx.count) trang ra \(u.lastPathComponent)" : "Tách không được"
    }
}

// MARK: - Giao diện lưới trang

struct PDFEditorView: View {
    @ObservedObject var model: PDFEditModel
    @State private var dropTarget: Int?

    private let cols = [GridItem(.adaptive(minimum: 150, maximum: 190), spacing: 18)]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            ScrollView {
                LazyVGrid(columns: cols, spacing: 18) {
                    ForEach(Array(model.pages.enumerated()), id: \.element) { i, p in
                        cell(i, p)
                    }
                }
                .padding(18)
                .id(model.version)
            }
            .background(Color(nsColor: .underPageBackgroundColor))
            .contentShape(Rectangle())
            .onTapGesture { model.selection = [] }
            .onDrop(of: [.fileURL, .text], isTargeted: nil) { providers in
                handleDrop(providers, at: model.doc.pageCount)
            }
            Divider()
            footer
        }
        .background(hiddenShortcuts)
    }

    private var toolbar: some View {
        let none = model.selection.isEmpty
        return HStack(spacing: 6) {
            tool("doc.badge.plus", "Chèn file…", "Chèn trang từ PDF hoặc ảnh vào sau trang đang chọn") { model.pickAndInsert() }
            tool("doc", "Trang trắng", "Chèn một trang trắng sau trang đang chọn") { model.insertBlank() }
            Divider().frame(height: 22)
            tool("rotate.left", "", "Xoay trái") { model.rotate(-90) }.disabled(none)
            tool("rotate.right", "", "Xoay phải") { model.rotate(90) }.disabled(none)
            tool("plus.square.on.square", "Nhân đôi", "Nhân đôi trang đang chọn") { model.duplicate() }.disabled(none)
            tool("pencil.and.outline", "Sửa nội dung", "Thêm chữ, che trắng, tô màu lên trang (nhấp đúp trang cũng được)") {
                if let i = model.selectedIndexes.first, let p = model.doc.page(at: i) { model.openContentEditor(p) }
            }.disabled(none)
            tool("square.and.arrow.up.on.square", "Tách trang", "Lưu các trang đang chọn thành file PDF mới") { model.extract() }.disabled(none)
            tool("trash", "Xóa", "Xóa trang đang chọn (⌫)") { model.deleteSelected() }.disabled(none)
            Spacer()
            tool("arrow.uturn.backward", "", "Hoàn tác (⌘Z)") { model.undo() }.disabled(!model.canUndo)
            Button("Lưu thành…") { model.saveAs() }.fixedSize()
            Button("Lưu") { model.save() }
                .keyboardShortcut("s", modifiers: .command)
                .buttonStyle(.borderedProminent)
                .disabled(!model.dirty)
        }
        .controlSize(.regular)
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func tool(_ symbol: String, _ title: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            if title.isEmpty { Image(systemName: symbol).frame(width: 18) }
            else { Label(title, systemImage: symbol).fixedSize() }
        }
        .help(help)
    }

    private func cell(_ i: Int, _ p: PDFPage) -> some View {
        let sel = model.selection.contains(ObjectIdentifier(p))
        return VStack(spacing: 6) {
            Image(nsImage: model.thumbnail(p))
                .resizable().aspectRatio(contentMode: .fit)
                .frame(height: 190)
                .shadow(color: .black.opacity(0.18), radius: 3, y: 1)
                .padding(6)
                .background(RoundedRectangle(cornerRadius: 8).fill(sel ? Color.accentColor.opacity(0.18) : .clear))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(sel ? Color.accentColor : .clear, lineWidth: 2.5))
                .overlay(alignment: .leading) {
                    if dropTarget == i {
                        Capsule().fill(Color.accentColor).frame(width: 4).offset(x: -11)
                    }
                }
            Text("\(i + 1)").font(.system(size: 11, weight: sel ? .semibold : .regular))
                .foregroundStyle(sel ? Color.accentColor : .secondary)
        }
        .contentShape(Rectangle())
        .onTapGesture { model.click(i) }
        .simultaneousGesture(TapGesture(count: 2).onEnded { model.openContentEditor(p) })
        .onDrag { NSItemProvider(object: "clipstack-page:\(i)" as NSString) }
        .onDrop(of: [.fileURL, .text], isTargeted: Binding(get: { dropTarget == i },
                                                          set: { dropTarget = $0 ? i : (dropTarget == i ? nil : dropTarget) })) {
            handleDrop($0, at: i)
        }
    }

    /// Thả trang (đổi chỗ) hoặc file từ Finder (chèn) vào trước trang `index`
    private func handleDrop(_ providers: [NSItemProvider], at index: Int) -> Bool {
        dropTarget = nil
        let files = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        if !files.isEmpty {
            var urls: [URL] = []
            let g = DispatchGroup()
            for pr in files {
                g.enter()
                _ = pr.loadObject(ofClass: URL.self) { u, _ in
                    DispatchQueue.main.async { if let u { urls.append(u) }; g.leave() }
                }
            }
            g.notify(queue: .main) { model.insert(files: urls.sorted { $0.lastPathComponent < $1.lastPathComponent }, at: index) }
            return true
        }
        guard let pr = providers.first(where: { $0.canLoadObject(ofClass: NSString.self) }) else { return false }
        _ = pr.loadObject(ofClass: NSString.self) { s, _ in
            guard let s = s as? String, s.hasPrefix("clipstack-page:"), let from = Int(s.dropFirst(15)) else { return }
            DispatchQueue.main.async { model.move(from: from, to: index) }
        }
        return true
    }

    private var footer: some View {
        HStack {
            Text(model.status.isEmpty
                 ? "Kéo trang để đổi thứ tự · kéo PDF/ảnh từ Finder vào để chèn · ⌘/⇧ bấm để chọn nhiều · nhấp đúp để sửa nội dung"
                 : model.status)
                .lineLimit(1)
            Spacer()
            Text("\(model.doc.pageCount) trang" + (model.selection.isEmpty ? "" : " · chọn \(model.selection.count)"))
        }
        .font(.system(size: 11)).foregroundStyle(.secondary)
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    /// Phím tắt: ⌫ xóa, ⌘Z hoàn tác, ⌘A chọn hết, ⇧⌘S lưu thành
    private var hiddenShortcuts: some View {
        ZStack {
            Button("") { model.deleteSelected() }.keyboardShortcut(.delete, modifiers: [])
            Button("") { model.undo() }.keyboardShortcut("z", modifiers: .command)
            Button("") { model.selectAll() }.keyboardShortcut("a", modifiers: .command)
            Button("") { model.saveAs() }.keyboardShortcut("s", modifiers: [.command, .shift])
        }
        .opacity(0).allowsHitTesting(false)
    }
}

// MARK: - Sửa nội dung trang

enum PDFTool: String, CaseIterable, Identifiable {
    case select = "Chọn chữ", text = "Thêm chữ", whiteout = "Che trắng", mark = "Tô màu", erase = "Gỡ"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .select: "cursorarrow"
        case .text: "textformat"
        case .whiteout: "rectangle.fill"
        case .mark: "highlighter"
        case .erase: "eraser"
        }
    }
    var hint: String {
        switch self {
        case .select: "Bôi đen, chép chữ như bình thường"
        case .text: "Gõ chữ ở ô bên trên rồi nhấp vào chỗ muốn đặt trên trang"
        case .whiteout: "Kéo một khung để che chữ/hình cũ (sau đó dùng Thêm chữ để viết đè = sửa chữ)"
        case .mark: "Kéo một khung để tô màu vàng nhạt"
        case .erase: "Nhấp vào chữ / khung che / màu tô đã thêm để gỡ"
        }
    }
}

final class PDFContentModel: ObservableObject {
    @Published var tool: PDFTool = .text
    @Published var text = ""
    @Published var fontSize: Double = 14
    @Published var color = Color.black
    @Published var canUndo = false
    var history: [(PDFAnnotation, PDFPage, added: Bool)] = [] { didSet { canUndo = !history.isEmpty } }
}

final class EditPDFView: PDFView {
    var model: PDFContentModel!
    private var start: (page: PDFPage, pt: NSPoint)?
    private var box: PDFAnnotation?

    override func mouseDown(with e: NSEvent) {
        guard model.tool != .select else { super.mouseDown(with: e); return }
        let v = convert(e.locationInWindow, from: nil)
        guard let page = page(for: v, nearest: true) else { return }
        let pt = convert(v, to: page)
        switch model.tool {
        case .text:
            let s = model.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty else { NSSound.beep(); return }
            let font = NSFont.systemFont(ofSize: model.fontSize)
            let lines = s.components(separatedBy: "\n")
            let w = lines.map { ($0 as NSString).size(withAttributes: [.font: font]).width }.max() ?? 0
            let h = font.boundingRectForFont.height * CGFloat(lines.count) + 4
            let a = PDFAnnotation(bounds: NSRect(x: pt.x, y: pt.y - h / 2, width: w + 10, height: h),
                                  forType: .freeText, withProperties: nil)
            a.contents = s
            a.font = font
            a.fontColor = NSColor(model.color)
            a.color = .clear
            let b = PDFBorder(); b.lineWidth = 0; a.border = b
            page.addAnnotation(a)
            model.history.append((a, page, true))
        case .whiteout, .mark:
            let a = PDFAnnotation(bounds: NSRect(origin: pt, size: .zero), forType: .square, withProperties: nil)
            let b = PDFBorder(); b.lineWidth = 0; a.border = b
            if model.tool == .whiteout {
                a.color = .white; a.interiorColor = .white
            } else {
                a.color = .clear; a.interiorColor = NSColor.systemYellow.withAlphaComponent(0.4)
            }
            page.addAnnotation(a)
            start = (page, pt)
            box = a
        case .erase:
            if let a = page.annotation(at: pt), [PDFAnnotationSubtype.freeText.rawValue, PDFAnnotationSubtype.square.rawValue]
                .contains(where: { a.type == $0 || "/" + (a.type ?? "") == $0 }) {
                page.removeAnnotation(a)
                model.history.append((a, page, false))
            } else { NSSound.beep() }
        case .select: break
        }
    }

    override func mouseDragged(with e: NSEvent) {
        guard let s = start, let a = box else { super.mouseDragged(with: e); return }
        let pt = convert(convert(e.locationInWindow, from: nil), to: s.page)
        a.bounds = NSRect(x: min(pt.x, s.pt.x), y: min(pt.y, s.pt.y), width: abs(pt.x - s.pt.x), height: abs(pt.y - s.pt.y))
        setNeedsDisplay(bounds)
    }

    override func mouseUp(with e: NSEvent) {
        guard let s = start, let a = box else { super.mouseUp(with: e); return }
        if a.bounds.width < 3 || a.bounds.height < 3 { s.page.removeAnnotation(a) }
        else { model.history.append((a, s.page, true)) }
        start = nil; box = nil
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        if model?.tool != .select && model?.tool != nil { addCursorRect(bounds, cursor: model.tool == .text ? .iBeam : .crosshair) }
    }
}

struct EditPDFRep: NSViewRepresentable {
    let doc: PDFDocument
    let page: PDFPage
    let model: PDFContentModel

    func makeNSView(context: Context) -> EditPDFView {
        let v = EditPDFView()
        v.model = model
        v.document = doc
        v.displayMode = .singlePageContinuous
        v.autoScales = true
        v.backgroundColor = .underPageBackgroundColor
        DispatchQueue.main.async { v.go(to: page) }
        return v
    }

    func updateNSView(_ v: EditPDFView, context: Context) { v.window?.invalidateCursorRects(for: v) }
}

struct PDFContentView: View {
    @ObservedObject var model: PDFContentModel
    let doc: PDFDocument
    let page: PDFPage
    let done: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Picker("", selection: $model.tool) {
                    ForEach(PDFTool.allCases) { t in Label(t.rawValue, systemImage: t.symbol).tag(t) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
                if model.tool == .text {
                    TextField("Chữ cần thêm…", text: $model.text).frame(minWidth: 160)
                    Stepper("\(Int(model.fontSize)) pt", value: $model.fontSize, in: 6...72).fixedSize()
                    ColorPicker("", selection: $model.color).labelsHidden()
                }
                Spacer()
                Button { undo() } label: { Image(systemName: "arrow.uturn.backward") }
                    .help("Hoàn tác (⌘Z)").keyboardShortcut("z", modifiers: .command).disabled(!model.canUndo)
                Button("Xong") { done() }.keyboardShortcut(.return, modifiers: .command).buttonStyle(.borderedProminent)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            Text(model.tool.hint + (model.tool == .whiteout ? " · lưu ý: chữ cũ bị che chứ chưa mất hẳn trong file" : ""))
                .font(.system(size: 11)).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.bottom, 6)
            Divider()
            EditPDFRep(doc: doc, page: page, model: model)
        }
    }

    private func undo() {
        guard let (a, p, added) = model.history.popLast() else { return }
        if added { p.removeAnnotation(a) } else { p.addAnnotation(a) }
    }
}

final class PDFContentWindow: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let onClosed: () -> Void
    private var closed = false

    init(model: PDFEditModel, page: PDFPage, parent: NSWindow, onClosed: @escaping () -> Void) {
        self.onClosed = onClosed
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 860, height: 760),
                          styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        super.init()
        let n = model.doc.index(for: page) + 1
        window.title = "Sửa nội dung — trang \(n) · \(model.url.lastPathComponent)"
        window.isReleasedWhenClosed = false
        window.delegate = self
        let host = NSHostingController(rootView: PDFContentView(model: PDFContentModel(), doc: model.doc, page: page) {
            [weak self] in self?.close()
        })
        host.sizingOptions = []
        window.contentViewController = host
        window.setContentSize(NSSize(width: 860, height: 760))
        let pf = parent.frame
        window.setFrameTopLeftPoint(NSPoint(x: pf.minX + 40, y: pf.maxY - 30))
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func close() { window.close() }

    func windowWillClose(_ notification: Notification) {
        guard !closed else { return }
        closed = true
        window.contentViewController = nil
        onClosed()
    }
}
