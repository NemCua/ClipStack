// Tiện ích Finder: chuột phải vào chỗ trống trong thư mục → "Tạo file mới" → chọn loại file.
// Tiện ích chạy trong hộp cát (không tự ghi file được) nên nhờ app ClipStack tạo qua đường dẫn clipstack://new

import Cocoa
import FinderSync
import UniformTypeIdentifiers

@objc(FinderSync)
final class FinderSync: FIFinderSync {
    override init() {
        super.init()
        watchVolumes()
        // cắm / rút ổ → cập nhật danh sách để menu chuột phải hiện cả trên ổ cắm ngoài
        let nc = NSWorkspace.shared.notificationCenter
        for n in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            nc.addObserver(forName: n, object: nil, queue: .main) { [weak self] _ in self?.watchVolumes() }
        }
    }

    /// Biểu tượng loại file cỡ menu (16 pt, 1x + 2x), vẽ một lần rồi dùng lại.
    /// Biểu tượng gốc của macOS chứa 32 bản vẽ tới 2048 px: gửi 12 cái sang Finder mỗi lần chuột phải
    /// là ~430 MB và hơn 1 giây, nên menu hiện rất chậm. Bản thu nhỏ chỉ ~6 KB một cái.
    private static var iconCache: [String: NSImage] = [:]
    static func smallIcon(_ ext: String) -> NSImage? {
        if let i = iconCache[ext] { return i }
        guard let t = UTType(filenameExtension: ext) else { return nil }
        let src = NSWorkspace.shared.icon(for: t)
        let side: CGFloat = 16
        let img = NSImage(size: NSSize(width: side, height: side))
        for scale in [1, 2] {
            guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(side) * scale, pixelsHigh: Int(side) * scale,
                                             bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { continue }
            rep.size = img.size
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
            NSGraphicsContext.current?.imageInterpolation = .high
            src.draw(in: NSRect(origin: .zero, size: img.size))
            NSGraphicsContext.restoreGraphicsState()
            img.addRepresentation(rep)
        }
        iconCache[ext] = img
        return img
    }

    private func watchVolumes() {
        let vols = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil, options: [.skipHiddenVolumes]) ?? []
        FIFinderSyncController.default().directoryURLs = Set([URL(fileURLWithPath: "/")] + vols)
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        // ổ cắm ngoài (bấm chuột phải ở thanh bên trái hoặc trên biểu tượng ổ): Eject khi ghi xong
        let picked = FIFinderSyncController.default().selectedItemURLs() ?? []
        let volumes = picked.filter { $0.pathComponents.count == 3 && $0.path.hasPrefix("/Volumes/") }
        if kind == .contextualMenuForSidebar {
            guard !volumes.isEmpty else { return nil }
            let m = NSMenu()
            m.addItem(ejectItem())
            return m
        }
        guard kind == .contextualMenuForContainer || kind == .contextualMenuForItems else { return nil }
        let menu = NSMenu()
        if kind == .contextualMenuForItems, !volumes.isEmpty, volumes.count == picked.count { menu.addItem(ejectItem()) }
        let top = NSMenuItem(title: "Tạo file mới", action: nil, keyEquivalent: "")
        top.image = NSImage(systemSymbolName: "doc.badge.plus", accessibilityDescription: nil)
        let sub = NSMenu()
        for (i, k) in NewFileKind.all.enumerated() {
            let it = NSMenuItem(title: "\(k.name)  (.\(k.ext))", action: #selector(create(_:)), keyEquivalent: "")
            it.tag = i
            it.image = Self.smallIcon(k.ext)
            sub.addItem(it)
        }
        top.submenu = sub
        menu.addItem(top)

        let term = NSMenuItem(title: "Mở Terminal tại đây", action: #selector(openTerminal(_:)), keyEquivalent: "")
        term.image = NSImage(systemSymbolName: "terminal", accessibilityDescription: nil)
        menu.addItem(term)

        // Chép đường dẫn: chọn file → đường dẫn file + thư mục chứa nó; nhấp chỗ trống → thư mục đang mở
        if kind == .contextualMenuForItems {
            let a = NSMenuItem(title: "Sao chép đường dẫn", action: #selector(copyPath(_:)), keyEquivalent: "")
            a.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            menu.addItem(a)
            let b = NSMenuItem(title: "Sao chép đường dẫn thư mục chứa", action: #selector(copyParent(_:)), keyEquivalent: "")
            b.image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil)
            menu.addItem(b)
            // Chia sẻ link công khai tạm thời (tmpfiles.org): ClipStack tải lên, chép link, hiện mã QR
            let share = NSMenuItem(title: "Chia sẻ link (tự xóa sau…)", action: nil, keyEquivalent: "")
            share.image = NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: nil)
            let sm = NSMenu()
            for (i, name) in ["1 giờ", "6 giờ", "24 giờ", "2 ngày"].enumerated() {
                let it = NSMenuItem(title: name, action: #selector(shareLink(_:)), keyEquivalent: "")
                it.tag = i
                sm.addItem(it)
            }
            share.submenu = sm
            menu.addItem(share)
            let sel = FIFinderSyncController.default().selectedItemURLs() ?? []
            // Nén / giải nén
            let arcExts: Set<String> = ["zip", "rar", "7z", "tar", "tgz", "gz", "bz2", "xz", "tbz", "txz"]
            if !sel.isEmpty, sel.allSatisfy({ arcExts.contains($0.pathExtension.lowercased()) }) {
                let x = NSMenuItem(title: "Giải nén tại đây", action: #selector(unzipHere(_:)), keyEquivalent: "")
                x.image = NSImage(systemSymbolName: "archivebox", accessibilityDescription: nil)
                menu.addItem(x)
            }
            let z = NSMenuItem(title: sel.count > 1 ? "Nén \(sel.count) mục thành .zip" : "Nén thành .zip",
                               action: #selector(zipItems(_:)), keyEquivalent: "")
            z.image = NSImage(systemSymbolName: "archivebox.fill", accessibilityDescription: nil)
            menu.addItem(z)
            // Sửa trang PDF: chỉ hiện khi mọi file đang chọn đều là PDF
            if !sel.isEmpty, sel.allSatisfy({ $0.pathExtension.lowercased() == "pdf" }) {
                let pdf = NSMenuItem(title: "Sửa trang PDF (xóa, chèn, xoay…)", action: #selector(editPDF(_:)), keyEquivalent: "")
                pdf.image = NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: nil)
                menu.addItem(pdf)
                let w = NSMenuItem(title: "Chuyển sang Word (.docx)", action: #selector(toWord(_:)), keyEquivalent: "")
                w.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: nil)
                menu.addItem(w)
            }
            let wordExts: Set<String> = ["docx", "doc", "rtf", "odt"]
            if !sel.isEmpty, sel.allSatisfy({ wordExts.contains($0.pathExtension.lowercased()) }) {
                let p = NSMenuItem(title: "Chuyển sang PDF", action: #selector(toPDF(_:)), keyEquivalent: "")
                p.image = NSImage(systemSymbolName: "doc.richtext", accessibilityDescription: nil)
                menu.addItem(p)
            }
        } else {
            let a = NSMenuItem(title: "Sao chép đường dẫn thư mục này", action: #selector(copyHere(_:)), keyEquivalent: "")
            a.image = NSImage(systemSymbolName: "link", accessibilityDescription: nil)
            menu.addItem(a)
        }
        return menu
    }

    private func copy(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(paths.joined(separator: "\n"), forType: .string)
    }

    @objc func copyPath(_ sender: NSMenuItem) {
        copy((FIFinderSyncController.default().selectedItemURLs() ?? []).map(\.path))
    }

    @objc func copyParent(_ sender: NSMenuItem) {
        var seen = Set<String>()
        let dirs = (FIFinderSyncController.default().selectedItemURLs() ?? [])
            .map { $0.deletingLastPathComponent().path }
            .filter { seen.insert($0).inserted }
        copy(dirs)
    }

    /// Thư mục để mở Terminal: chọn đúng một thư mục → thư mục đó, còn lại → thư mục đang mở
    @objc func openTerminal(_ sender: NSMenuItem) {
        let c = FIFinderSyncController.default()
        var dir = c.targetedURL()
        if let sel = c.selectedItemURLs(), sel.count == 1,
           (try? sel[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
           (try? sel[0].resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
            dir = sel[0]
        }
        guard let dir else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = "terminal"
        comps.queryItems = [URLQueryItem(name: "dir", value: dir.path)]
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }

    @objc func shareLink(_ sender: NSMenuItem) {
        let codes = ["1h", "6h", "24h", "48h"]
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !files.isEmpty, codes.indices.contains(sender.tag) else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = "share"
        comps.queryItems = [URLQueryItem(name: "time", value: codes[sender.tag])] + files.map { URLQueryItem(name: "p", value: $0.path) }
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }

    @objc func editPDF(_ sender: NSMenuItem) {
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !files.isEmpty else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = "pdf"
        comps.queryItems = files.map { URLQueryItem(name: "p", value: $0.path) }
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }

    private func ejectItem() -> NSMenuItem {
        let it = NSMenuItem(title: "Eject khi ghi xong", action: #selector(ejectWhenDone(_:)), keyEquivalent: "")
        it.image = NSImage(systemSymbolName: "eject", accessibilityDescription: nil)
        return it
    }
    @objc func ejectWhenDone(_ sender: NSMenuItem) { send("eject") }

    @objc func zipItems(_ sender: NSMenuItem) { send("zip") }
    @objc func unzipHere(_ sender: NSMenuItem) { send("unzip") }

    private func send(_ host: String) {
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !files.isEmpty else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = host
        comps.queryItems = files.map { URLQueryItem(name: "p", value: $0.path) }
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }

    @objc func toWord(_ sender: NSMenuItem) { convert(to: "docx") }
    @objc func toPDF(_ sender: NSMenuItem) { convert(to: "pdf") }

    private func convert(to: String) {
        let files = FIFinderSyncController.default().selectedItemURLs() ?? []
        guard !files.isEmpty else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = "convert"
        comps.queryItems = [URLQueryItem(name: "to", value: to)] + files.map { URLQueryItem(name: "p", value: $0.path) }
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }

    @objc func copyHere(_ sender: NSMenuItem) {
        if let u = FIFinderSyncController.default().targetedURL() { copy([u.path]) }
    }

    @objc func create(_ sender: NSMenuItem) {
        let c = FIFinderSyncController.default()
        var dir = c.targetedURL()
        // nhấp chuột phải vào đúng một thư mục → tạo bên trong thư mục đó
        if let sel = c.selectedItemURLs(), sel.count == 1,
           (try? sel[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true,
           (try? sel[0].resourceValues(forKeys: [.isPackageKey]).isPackage) != true {
            dir = sel[0]
        }
        guard let dir, NewFileKind.all.indices.contains(sender.tag) else { return }
        var comps = URLComponents()
        comps.scheme = "clipstack"
        comps.host = "new"
        comps.queryItems = [URLQueryItem(name: "ext", value: NewFileKind.all[sender.tag].ext),
                            URLQueryItem(name: "dir", value: dir.path)]
        if let u = comps.url { NSWorkspace.shared.open(u) }
    }
}
