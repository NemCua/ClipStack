// Nén / giải nén từ chuột phải Finder, có thanh tiến trình (% thật) và nút × để hủy.
// Nén: ra .zip bằng `ditto` của macOS (giữ đúng tên tiếng Việt, mở được trên Windows).
// Giải nén: .zip bằng `ditto`; .rar .7z .tar .tar.gz .tgz .tar.bz2 .tar.xz bằng `tar` (libarchive) có sẵn trong macOS.
// Kết quả nằm cạnh file gốc; file gốc giữ nguyên.

import AppKit
import Darwin

enum Archive {
    static let extractable: Set<String> = ["zip", "rar", "7z", "tar", "tgz", "gz", "bz2", "xz", "tbz", "txz"]

    /// clipstack://zip?p=... | clipstack://unzip?p=...
    static func handle(_ u: URL) {
        let files = (URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? [])
            .filter { $0.name == "p" }.compactMap(\.value).map { URL(fileURLWithPath: $0) }
        guard !files.isEmpty else { return }
        if u.host == "zip" { zip(files) } else { files.forEach(extract) }
    }

    // MARK: Nén

    static func zip(_ items: [URL]) {
        let fm = FileManager.default
        let dir = items[0].deletingLastPathComponent()
        let isDir = (try? items[0].resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let base = items.count > 1 ? "Lưu trữ"
            : isDir ? items[0].lastPathComponent : items[0].deletingPathExtension().lastPathComponent
        let out = unique(dir.appendingPathComponent(base + ".zip"))
        let total = items.reduce(Int64(0)) { $0 + size(of: $1) }
        var proc: Process?
        let t = TaskProgress.start("Đang nén", detail: out.lastPathComponent, value: 0,
                                   file: items.count == 1 ? items[0] : nil, symbol: "archivebox",
                                   onCancel: { proc?.terminate() })
        DispatchQueue.global(qos: .userInitiated).async {
            // nhiều mục: gom vào thư mục tạm (bản sao APFS, không tốn dung lượng) để nén chung một file
            var staging: URL?
            var src = items[0]
            if items.count > 1 {
                let s = dir.appendingPathComponent(".clipstack-zip-" + UUID().uuidString)
                do {
                    try fm.createDirectory(at: s, withIntermediateDirectories: false)
                    for i in items { try fm.copyItem(at: i, to: s.appendingPathComponent(i.lastPathComponent)) }
                } catch {
                    try? fm.removeItem(at: s)
                    t.fail("Không nén được: \(error.localizedDescription)"); return
                }
                staging = s; src = s
            }
            defer { if let staging { try? fm.removeItem(at: staging) } }
            var args = ["-V", "-c", "-k", "--sequesterRsrc"]
            if items.count == 1 && isDir { args.append("--keepParent") }   // thư mục: giữ tên thư mục trong file nén
            args += [src.path, out.path]
            let srcReal = real(src), outReal = real(dir) + "/" + out.lastPathComponent
            let ok = run("/usr/bin/ditto", args, started: { proc = $0 }) { pid, done in
                guard total > 0 else { return }
                let reading = readOffset(pid: pid, under: srcReal, excluding: outReal)
                t.update(min(0.99, Double(done + reading) / Double(total)))
            }
            if t.isCancelled { try? fm.removeItem(at: out); return }
            if ok {
                let s = ByteCountFormatter.string(fromByteCount: size(of: out), countStyle: .file)
                t.update(1, detail: "\(out.lastPathComponent) · \(s)")
                t.finish("Đã nén \(items.count == 1 ? items[0].lastPathComponent : "\(items.count) mục")")
            } else {
                try? fm.removeItem(at: out)
                t.fail("Không nén được")
            }
            appLog("zip \(items.count) mục → \(out.lastPathComponent): ok=\(ok)")
        }
    }

    // MARK: Giải nén

    static func extract(_ arc: URL) {
        let fm = FileManager.default
        let dir = arc.deletingLastPathComponent()
        let isZip = arc.pathExtension.lowercased() == "zip"
        var proc: Process?
        let t = TaskProgress.start("Đang giải nén", detail: arc.lastPathComponent, value: 0, file: arc,
                                   symbol: "archivebox", onCancel: { proc?.terminate() })
        DispatchQueue.global(qos: .userInitiated).async {
            let tmp = dir.appendingPathComponent(".clipstack-unzip-" + UUID().uuidString)
            defer { try? fm.removeItem(at: tmp) }
            do { try fm.createDirectory(at: tmp, withIntermediateDirectories: false) }
            catch { t.fail("Không giải nén được: \(error.localizedDescription)"); return }

            // tiến độ = đã đọc tới đâu trong file nén / dung lượng file nén
            let arcReal = real(arc)
            let arcSize = Double(size(of: arc))
            let tick: (pid_t, Int64) -> Void = { pid, _ in
                if arcSize > 0 { t.update(min(0.99, Double(readOffset(pid: pid, under: arcReal)) / arcSize)) }
            }
            let ok = isZip
                ? run("/usr/bin/ditto", ["-V", "-x", "-k", arc.path, tmp.path], started: { proc = $0 }, tick: tick)
                : run("/usr/bin/tar", ["-xf", arc.path, "-C", tmp.path], started: { proc = $0 }, tick: tick)
            if t.isCancelled { return }
            guard ok else { t.fail("Không giải nén được (file hỏng, có mật khẩu hoặc định dạng lạ)"); return }

            // bỏ __MACOSX; chỉ có 1 mục thì đưa thẳng ra ngoài, nhiều mục thì gom vào thư mục mang tên file nén
            try? fm.removeItem(at: tmp.appendingPathComponent("__MACOSX"))
            let top = (try? fm.contentsOfDirectory(at: tmp, includingPropertiesForKeys: nil)) ?? []
            var base = arc.deletingPathExtension()
            if base.pathExtension.lowercased() == "tar" { base = base.deletingPathExtension() }
            let result: URL
            do {
                if top.count == 1 {
                    result = unique(dir.appendingPathComponent(top[0].lastPathComponent))
                    try fm.moveItem(at: top[0], to: result)
                } else {
                    result = unique(dir.appendingPathComponent(base.lastPathComponent))
                    try fm.moveItem(at: tmp, to: result)
                }
            } catch { t.fail("Không giải nén được: \(error.localizedDescription)"); return }
            t.update(1, detail: result.lastPathComponent)
            t.finish("Đã giải nén \(arc.lastPathComponent)")
            appLog("unzip \(arc.lastPathComponent) → \(result.lastPathComponent)")
        }
    }

    // MARK: Phụ trợ

    /// Chạy lệnh và gọi `tick` mỗi 0,15 giây với: pid, tổng byte các file đã xong (dòng "N bytes for" của ditto -V)
    /// Dòng báo lỗi cuối cùng của lệnh vừa chạy (để hiện cho người dùng)
    static var lastError = ""

    static func run(_ path: String, _ args: [String], started: (Process) -> Void,
                            tick: @escaping (_ pid: pid_t, _ doneBytes: Int64) -> Void) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let lock = NSLock()
        var bytes: Int64 = 0
        var buf = Data()
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            guard !d.isEmpty else { return }
            buf.append(d)
            while let nl = buf.firstIndex(of: 10) {
                let line = String(decoding: buf[buf.startIndex..<nl], as: UTF8.self)
                buf.removeSubrange(buf.startIndex...nl)
                if line.contains(" bytes for ") {
                    lock.lock(); bytes += Int64(line.split(separator: " ").first ?? "") ?? 0; lock.unlock()
                } else if !line.isEmpty && !line.hasPrefix(">>>") {
                    lock.lock(); lastError = line; lock.unlock()        // dòng báo lỗi của ditto / tar
                }
            }
        }
        lastError = ""
        do { try p.run() } catch { pipe.fileHandleForReading.readabilityHandler = nil; lastError = error.localizedDescription; return false }
        started(p)
        while p.isRunning {
            lock.lock(); let b = bytes; lock.unlock()
            tick(p.processIdentifier, b)
            Thread.sleep(forTimeInterval: 0.15)
        }
        pipe.fileHandleForReading.readabilityHandler = nil
        return p.terminationReason == .exit && p.terminationStatus == 0
    }

    /// Tiến trình `pid` đang đọc tới đâu trong các file nằm dưới `prefix` (cộng vị trí đọc của các file đang mở)
    static func readOffset(pid: pid_t, under prefix: String, excluding: String = "") -> Int64 {
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return 0 }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, size) }
        guard got > 0 else { return 0 }
        var total: Int64 = 0
        for fd in fds.prefix(Int(got) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var vi = vnode_fdinfowithpath()
            let r = proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &vi, Int32(MemoryLayout<vnode_fdinfowithpath>.size))
            guard r > 0 else { continue }
            let path = withUnsafeBytes(of: vi.pvip.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if path.hasPrefix(prefix) && path != excluding { total += vi.pfi.fi_offset }
        }
        return total
    }

    /// Đường dẫn thật (/tmp → /private/tmp…) để so với đường dẫn macOS báo về
    static func real(_ u: URL) -> String {
        guard let r = realpath(u.path, nil) else { return u.path }
        defer { free(r) }
        return String(cString: r)
    }

    private static func capture(_ path: String, _ args: [String]) -> String {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return "" }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Tổng dung lượng file (cả thư mục con)
    static func size(of u: URL) -> Int64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .fileSizeKey]
        if let v = try? u.resourceValues(forKeys: Set(keys)), v.isRegularFile == true { return Int64(v.fileSize ?? 0) }
        var total: Int64 = 0
        for case let f as URL in FileManager.default.enumerator(at: u, includingPropertiesForKeys: keys) ?? .init() {
            if let v = try? f.resourceValues(forKeys: Set(keys)), v.isRegularFile == true { total += Int64(v.fileSize ?? 0) }
        }
        return total
    }

    /// Trùng tên thì thêm (2), (3)…
    static func unique(_ u: URL) -> URL {
        let fm = FileManager.default
        guard fm.fileExists(atPath: u.path) else { return u }
        let dir = u.deletingLastPathComponent(), ext = u.pathExtension
        let base = ext.isEmpty ? u.lastPathComponent : u.deletingPathExtension().lastPathComponent
        var n = 2
        while true {
            let c = dir.appendingPathComponent("\(base) (\(n))" + (ext.isEmpty ? "" : ".\(ext)"))
            if !fm.fileExists(atPath: c.path) { return c }
            n += 1
        }
    }
}
