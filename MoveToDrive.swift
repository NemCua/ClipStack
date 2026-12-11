// ⇧⌘M: chuyển các mục đang chọn trong Finder sang ổ cắm ngoài (một ổ: chuyển luôn; nhiều ổ: bảng chọn ổ).
// Chép bằng ditto (giữ nguyên ngày tạo, quyền, thẻ…), chép xong đủ mới xóa bản gốc — như kéo thả có giữ ⌘ trong Finder.
// Trùng tên trên ổ thì thêm (2), (3)… Bấm × để dừng: phần đang chép dở bị bỏ, bản gốc còn nguyên.

import AppKit

enum MoveToDrive {
    private static var busy = false

    static func hotkey() {
        let items = finderSelection()
        guard !items.isEmpty else {
            note("Chưa chọn mục nào trong Finder", "Bấm một lần vào file / thư mục rồi nhấn \(Shortcuts.label("move"))")
            return
        }
        let drives = ExternalDrive.all()
        guard !drives.isEmpty else { note("Không có ổ cắm ngoài nào", ""); return }
        if drives.count == 1 { move(items, to: drives[0]); return }
        EjectList.shared.show(drives, title: "Chuyển \(items.count) mục sang ổ nào?", symbol: "arrow.right") { move(items, to: $0) }
    }

    /// clipstack://move?p=…&p=… (chuyển sang ổ cắm ngoài, như ⇧⌘M)
    static func handle(_ u: URL) {
        let items = (URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .filter { $0.name == "p" }.compactMap(\.value).map { URL(fileURLWithPath: $0) }
        guard !items.isEmpty else { return }
        let drives = ExternalDrive.all()
        guard !drives.isEmpty else { note("Không có ổ cắm ngoài nào", ""); return }
        if drives.count == 1 { move(items, to: drives[0]); return }
        EjectList.shared.show(drives, title: "Chuyển \(items.count) mục sang ổ nào?", symbol: "arrow.right") { move(items, to: $0) }
    }

    private static func note(_ title: String, _ detail: String) {
        let t = TaskProgress.start(title, detail: detail, value: nil, symbol: "externaldrive")
        t.fail(title)
    }

    /// Các mục đang chọn trong Finder (cửa sổ phía trước hoặc màn hình nền)
    static func finderSelection() -> [URL] {
        let src = """
        tell application "Finder"
            set out to ""
            repeat with i in (get selection)
                set out to out & POSIX path of (i as alias) & linefeed
            end repeat
            return out
        end tell
        """
        var err: NSDictionary?
        let r = NSAppleScript(source: src)?.executeAndReturnError(&err)
        if let err { appLog("⇧⌘M: không hỏi được Finder: \(err)") }
        return (r?.stringValue ?? "").split(separator: "\n").map { URL(fileURLWithPath: String($0)) }
    }

    static func move(_ items: [URL], to drive: ExternalDrive) {
        guard !busy else { return }
        let vol = drive.url.path
        let todo = items.filter { !$0.path.hasPrefix(vol + "/") && $0.path != vol }   // đã nằm trên ổ đó thì bỏ qua
        guard !todo.isEmpty else { note("Các mục này đã ở trên “\(drive.name)”", ""); return }
        busy = true
        DriveGuard.shared.quiet.insert(vol)
        var proc: Process?
        let t = TaskProgress.start("Đang chuyển sang \(drive.name)", detail: "Đang tính dung lượng…", value: 0,
                                   file: todo.count == 1 ? todo[0] : drive.url, onCancel: { proc?.terminate() })
        DispatchQueue.global(qos: .userInitiated).async {
            defer { DispatchQueue.main.async { busy = false; DriveGuard.shared.quiet.remove(vol) } }
            // xin quyền trước: tự ClipStack đọc ổ và thư mục nguồn → macOS hiện hộp hỏi (chỉ lần đầu)
            let fm = FileManager.default
            var denied: String?
            if (try? fm.contentsOfDirectory(atPath: vol)) == nil { denied = "ổ đĩa di động (\(drive.name))" }
            for p in Set(todo.map { $0.deletingLastPathComponent().path }) where denied == nil {
                if (try? fm.contentsOfDirectory(atPath: p)) == nil { denied = "thư mục “\((p as NSString).lastPathComponent)”" }
            }
            if let denied {
                t.update(nil, detail: "Bật ClipStack trong Quyền riêng tư → Tệp và thư mục")
                t.fail("ClipStack chưa được phép truy cập \(denied)")
                appLog("⇧⌘M: chưa có quyền \(denied)")
                DispatchQueue.main.async { openPrivacy() }
                return
            }
            let sizes = todo.map { Archive.size(of: $0) }
            let total = max(1, sizes.reduce(0, +))
            let free = (try? drive.url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity).flatMap { $0 } ?? Int.max
            guard Int64(free) > total else {
                t.fail("“\(drive.name)” không đủ chỗ (cần \(fmt(total)), còn \(fmt(Int64(free))))")
                return
            }
            var done: Int64 = 0
            var moved: [URL] = []
            let start = Date()
            for (i, src) in todo.enumerated() {
                if t.isCancelled { break }
                let dst = Archive.unique(drive.url.appendingPathComponent(src.lastPathComponent))
                let srcReal = Archive.real(src)
                let ok = Archive.run("/usr/bin/ditto", ["-V", src.path, dst.path], started: { proc = $0 }) { pid, finished in
                    let now = done + finished + Archive.readOffset(pid: pid, under: srcReal)
                    let secs = Date().timeIntervalSince(start)
                    let speed = secs > 0.5 ? " · \(fmt(Int64(Double(now) / secs)))/s" : ""
                    let name = todo.count > 1 ? "\(i + 1)/\(todo.count) · \(src.lastPathComponent)" : src.lastPathComponent
                    t.update(min(0.99, Double(now) / Double(total)), detail: "\(name) · \(fmt(now))/\(fmt(total))\(speed)")
                }
                // dừng giữa chừng hoặc lỗi: bỏ bản chép dở, giữ nguyên bản gốc
                guard ok, !t.isCancelled, FileManager.default.fileExists(atPath: dst.path),
                      Archive.size(of: dst) >= sizes[i] else {
                    try? FileManager.default.removeItem(at: dst)
                    appLog("⇧⌘M lỗi ditto: ok=\(ok) \(Archive.lastError)")
                    if !t.isCancelled {
                        t.update(nil, detail: Archive.lastError.isEmpty ? "Bản gốc vẫn còn nguyên" : Archive.lastError)
                        t.fail("Lỗi khi chép “\(src.lastPathComponent)” — bản gốc vẫn còn")
                    }
                    break
                }
                done += sizes[i]
                do { try FileManager.default.removeItem(at: src) }      // chép đủ rồi mới xóa bản gốc
                catch { appLog("⇧⌘M: không xóa được bản gốc \(src.path): \(error.localizedDescription)") }
                moved.append(dst)
            }
            appLog("⇧⌘M → \(drive.name): \(moved.count)/\(todo.count) mục, \(fmt(done))")
            if t.isCancelled {
                if !moved.isEmpty { DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting(moved) } }
                return
            }
            if moved.count < todo.count { return }                     // đã báo lỗi ở trên
            t.update(0.995, detail: "Đang đẩy dữ liệu xuống ổ…")
            sync()
            DispatchQueue.main.async { NSWorkspace.shared.activateFileViewerSelecting(moved) }
            t.update(1, detail: "\(moved.count) mục · \(fmt(done)) · rút lúc này an toàn")
            t.finish("Đã chuyển sang \(drive.name)",
                     action: (title: "Eject", symbol: "eject", run: { DriveEject.ejectWhenIdle(drive.url) }))
        }
    }

    /// Mở Cài đặt → Quyền riêng tư → Tệp và thư mục
    static func openPrivacy() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(u)
        }
    }

    private static func fmt(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }
}
