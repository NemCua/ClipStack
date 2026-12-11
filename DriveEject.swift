// Ổ cắm ngoài (SSD, USB…): "Eject khi xong" — chờ tới khi ổ ngừng ghi và không còn app nào mở file trên ổ,
// rồi đẩy dữ liệu xuống ổ (sync) và Eject. Không theo hẹn giờ: ghi xong lúc nào thì Eject lúc đó.
// Mở từ menu 📋 → Ổ cắm ngoài, hoặc chuột phải ổ trong Finder.

import AppKit
import SwiftUI
import IOKit
import Darwin

@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func ejectResponsiblePid(_ pid: pid_t) -> pid_t

struct ExternalDrive {
    let url: URL
    let name: String
    let total: Int64
    let free: Int64

    /// Các ổ cắm ngoài trên máy (bỏ ổ mạng)
    static func all() -> [ExternalDrive] {
        let keys: [URLResourceKey] = [.volumeNameKey, .volumeIsEjectableKey, .volumeIsInternalKey, .volumeIsLocalKey,
                                      .volumeTotalCapacityKey, .volumeAvailableCapacityKey, .volumeIsRootFileSystemKey]
        return (FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? [])
            .compactMap { u in
                guard let v = try? u.resourceValues(forKeys: Set(keys)), v.volumeIsLocal == true,
                      v.volumeIsRootFileSystem != true, v.volumeIsEjectable == true || v.volumeIsInternal == false
                else { return nil }
                return ExternalDrive(url: u, name: v.volumeName ?? u.lastPathComponent,
                                     total: Int64(v.volumeTotalCapacity ?? 0), free: Int64(v.volumeAvailableCapacity ?? 0))
            }
    }
}

enum DriveEject {
    fileprivate(set) static var watching: Set<String> = []

    /// clipstack://eject?p=/Volumes/Tên ổ
    static func handle(_ u: URL) {
        for it in URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? [] where it.name == "p" {
            if let v = it.value { ejectWhenIdle(URL(fileURLWithPath: v)) }
        }
    }

    static func ejectWhenIdle(_ vol: URL) {
        let path = vol.path
        guard !watching.contains(path) else { return }
        watching.insert(path)
        let name = vol.lastPathComponent
        let t = TaskProgress.start("Chờ để Eject “\(name)”", detail: "Đang kiểm tra ổ…", value: nil,
                                   file: vol, onCancel: {})
        DispatchQueue.global(qos: .utility).async {
            defer { DispatchQueue.main.async { watching.remove(path) } }
            let disk = physicalDisk(of: path)
            var lastBytes = writtenBytes(disk)
            var lastTime = Date()
            var quietSince: Date?
            while !t.isCancelled {
                Thread.sleep(forTimeInterval: 0.5)
                guard FileManager.default.fileExists(atPath: path) else { t.finish("“\(name)” đã được tháo"); return }
                let now = Date()
                let b = writtenBytes(disk)
                let rate = Double(max(0, b - lastBytes)) / now.timeIntervalSince(lastTime)
                lastBytes = b; lastTime = now
                let users = appsUsing(path)
                if rate > 64 * 1024 {
                    quietSince = nil
                    t.update(nil, detail: "Đang ghi \(ByteCountFormatter.string(fromByteCount: Int64(rate), countStyle: .file))/s")
                } else if !users.isEmpty {
                    quietSince = nil
                    t.update(nil, detail: "Đang mở file trên ổ: " + users.joined(separator: ", "))
                } else {
                    if quietSince == nil { quietSince = now }
                    t.update(nil, detail: "Ổ đã rảnh, chuẩn bị Eject…")
                    if now.timeIntervalSince(quietSince!) >= 2 { break }      // rảnh liên tục 2 giây
                }
            }
            if t.isCancelled { return }

            sync()                                         // đẩy hết dữ liệu còn trong bộ nhớ xuống ổ
            t.update(nil, detail: "Đang Eject…")
            var lastError = ""
            for _ in 0..<6 {                               // Spotlight… có thể giữ ổ thêm chút
                do {
                    try NSWorkspace.shared.unmountAndEjectDevice(at: URL(fileURLWithPath: path))
                    t.finish("Đã Eject “\(name)”, rút ổ được rồi")
                    appLog("eject \(name): ok")
                    return
                } catch { lastError = error.localizedDescription }
                if t.isCancelled { return }
                Thread.sleep(forTimeInterval: 1.5)
            }
            let users = appsUsing(path)
            t.update(nil, detail: users.isEmpty ? lastError : "Đang dùng ổ: " + users.joined(separator: ", "))
            t.fail("Chưa Eject được “\(name)”")
            appLog("eject \(name) lỗi: \(lastError)")
        }
    }

    // MARK: Đo ghi của ổ

    /// Ổ vật lý chứa volume (APFS: lấy ổ chứa container), ví dụ "disk4"
    static func physicalDisk(of path: String) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/sbin/diskutil")
        p.arguments = ["info", "-plist", path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let d = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let info = try? PropertyListSerialization.propertyList(from: d, format: nil) as? [String: Any] else { return nil }
        var id = (info["APFSPhysicalStores"] as? [[String: Any]])?.first?["APFSPhysicalStore"] as? String
            ?? info["ParentWholeDisk"] as? String
        // "disk4s2" → "disk4"
        if let s = id, let r = s.range(of: #"^disk\d+"#, options: .regularExpression) { id = String(s[r]) }
        return id
    }

    /// Tổng byte đã ghi xuống ổ (thống kê của driver ổ cứng trong IOKit)
    static func writtenBytes(_ bsd: String?) -> Int64 { ioBytes(bsd).write }

    /// Tổng byte đã đọc / đã ghi của ổ từ lúc cắm
    static func ioBytes(_ bsd: String?) -> (read: Int64, write: Int64) {
        guard let bsd, let match = IOBSDNameMatching(kIOMainPortDefault, 0, bsd) else { return (0, 0) }
        let media = IOServiceGetMatchingService(kIOMainPortDefault, match)
        guard media != 0 else { return (0, 0) }
        defer { IOObjectRelease(media) }
        var entry = media
        IOObjectRetain(entry)
        for _ in 0..<8 {
            if IOObjectConformsTo(entry, "IOBlockStorageDriver") != 0,
               let stats = IORegistryEntryCreateCFProperty(entry, "Statistics" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? [String: Any] {
                IOObjectRelease(entry)
                return ((stats["Bytes (Read)"] as? NSNumber)?.int64Value ?? 0,
                        (stats["Bytes (Write)"] as? NSNumber)?.int64Value ?? 0)
            }
            var parent: io_registry_entry_t = 0
            let r = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent)
            IOObjectRelease(entry)
            guard r == KERN_SUCCESS else { return (0, 0) }
            entry = parent
        }
        IOObjectRelease(entry)
        return (0, 0)
    }

    // MARK: App nào đang mở file trên ổ

    /// Tên các app đang mở file (hoặc đang đứng trong thư mục, như Terminal) trên ổ
    static func appsUsing(_ volPath: String) -> [String] {
        let prefix = volPath.hasSuffix("/") ? volPath : volPath + "/"
        let me = getpid()
        var count = proc_listallpids(nil, 0)
        guard count > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(count) + 32)
        count = pids.withUnsafeMutableBytes { proc_listallpids($0.baseAddress, Int32($0.count)) }
        var names = Set<String>()
        for pid in pids.prefix(Int(max(0, count))) where pid > 0 && pid != me {
            if uses(pid: pid, prefix: prefix, root: volPath) { names.insert(appName(pid)) }
        }
        return names.sorted()
    }

    private static func uses(pid: pid_t, prefix: String, root: String) -> Bool {
        // thư mục đang đứng (Terminal cd vào ổ cũng chặn Eject)
        var vpi = proc_vnodepathinfo()
        if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &vpi, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 {
            let cwd = withUnsafeBytes(of: vpi.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if cwd == root || cwd.hasPrefix(prefix) { return true }
        }
        let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard size > 0 else { return false }
        let stride = MemoryLayout<proc_fdinfo>.stride
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / stride)
        let got = fds.withUnsafeMutableBytes { proc_pidinfo(pid, PROC_PIDLISTFDS, 0, $0.baseAddress, size) }
        guard got > 0 else { return false }
        for fd in fds.prefix(Int(got) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
            var vi = vnode_fdinfowithpath()
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &vi, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 else { continue }
            let p = withUnsafeBytes(of: vi.pvip.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            if p.hasPrefix(prefix) { return true }
        }
        return false
    }

    private static func appName(_ pid: pid_t) -> String {
        // tiến trình phụ (Helper…) → tên app chính chịu trách nhiệm
        let owner = ejectResponsiblePid(pid)
        for p in [owner, pid] where p > 0 {
            if let app = NSRunningApplication(processIdentifier: p), let n = app.localizedName { return n }
        }
        var buf = [CChar](repeating: 0, count: 256)
        proc_name(pid, &buf, 256)
        return String(cString: buf)
    }

    // MARK: Menu 📋 → Ổ cắm ngoài

    static func fill(_ menu: NSMenu, target: AnyObject, action: Selector) {
        menu.removeAllItems()
        let drives = ExternalDrive.all()
        if drives.isEmpty {
            let it = NSMenuItem(title: "Không có ổ nào đang cắm", action: nil, keyEquivalent: "")
            it.isEnabled = false
            menu.addItem(it)
            return
        }
        for d in drives {
            let used = ByteCountFormatter.string(fromByteCount: d.total - d.free, countStyle: .file)
            let total = ByteCountFormatter.string(fromByteCount: d.total, countStyle: .file)
            let busy = watching.contains(d.url.path)
            let it = NSMenuItem(title: busy ? "\(d.name) — đang chờ để Eject…" : "Eject “\(d.name)” khi ghi xong  (\(used)/\(total))",
                                action: busy ? nil : action, keyEquivalent: "")
            it.target = target
            it.representedObject = d.url
            let img = NSWorkspace.shared.icon(forFile: d.url.path)
            img.size = NSSize(width: 16, height: 16)
            it.image = img
            menu.addItem(it)
        }
    }
}

/// Menu con "Ổ cắm ngoài" trong menu 📋, làm mới mỗi lần mở
final class DriveSubmenu: NSMenu, NSMenuDelegate {
    init() {
        super.init(title: "Ổ cắm ngoài")
        delegate = self
    }
    required init(coder: NSCoder) { fatalError() }
    func menuNeedsUpdate(_ menu: NSMenu) { DriveEject.fill(menu, target: self, action: #selector(pick(_:))) }
    @objc func pick(_ sender: NSMenuItem) {
        if let u = sender.representedObject as? URL { DriveEject.ejectWhenIdle(u) }
    }
}

// MARK: - Canh ổ: làm việc liên tục mà vẫn rút được an toàn

/// Khi có ổ cắm ngoài: hiện biểu tượng ổ trên thanh menu.
/// Mỗi lần ổ ghi xong và rảnh 1,5 giây → đẩy hết dữ liệu xuống ổ (sync) → biểu tượng xanh = rút lúc này an toàn.
/// Đang ghi / chưa đẩy xong → biểu tượng cam = đừng rút.
final class DriveGuard: NSObject, NSMenuDelegate {
    static let shared = DriveGuard()

    private struct Watch {
        let drive: ExternalDrive
        let disk: String?
        var lastBytes: Int64             // byte đã ghi (lần đọc trước)
        var lastRead: Int64 = 0
        var rate: Double = 0             // tốc độ ghi
        var readRate: Double = 0
        var dirty = false                // có dữ liệu mới ghi, chưa đẩy xuống ổ
        var quietSince: Date?
        // đợt chuyển dữ liệu đang diễn ra (để hiện thẻ tiến trình)
        var burstRead: Int64 = 0
        var burstWrite: Int64 = 0
        var task: TaskProgress?
    }

    private var watches: [String: Watch] = [:]
    private var timer: Timer?
    private var item: NSStatusItem?
    private var lastTick = Date()
    private var syncing = false
    private var doneCards: [String: TaskProgress] = [:]
    /// Ổ đang có việc khác hiện thẻ riêng (ví dụ ⇧⌘M chuyển file): không hiện thẻ "Đang ghi" trùng
    var quiet: Set<String> = []   // thẻ "Xong … Eject" đang hiện của từng ổ

    /// Tự Eject mọi ổ cắm ngoài khi máy đi ngủ (gập máy) — tắt sẵn
    var ejectOnSleep: Bool {
        get { UserDefaults.standard.bool(forKey: "driveEjectOnSleep") }
        set { UserDefaults.standard.set(newValue, forKey: "driveEjectOnSleep") }
    }

    func start() {
        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didMountNotification, object: nil)
        nc.addObserver(self, selector: #selector(refresh), name: NSWorkspace.didUnmountNotification, object: nil)
        nc.addObserver(self, selector: #selector(willSleep), name: NSWorkspace.willSleepNotification, object: nil)
        refresh()
    }

    @objc private func refresh() {
        let drives = ExternalDrive.all()
        var next: [String: Watch] = [:]
        for d in drives {
            if let w = watches[d.url.path] { next[d.url.path] = w; continue }
            let disk = DriveEject.physicalDisk(of: d.url.path)
            let io = DriveEject.ioBytes(disk)
            next[d.url.path] = Watch(drive: d, disk: disk, lastBytes: io.write, lastRead: io.read)
        }
        watches = next
        for (k, t) in doneCards where watches[k] == nil { t.dismiss(); doneCards[k] = nil }   // ổ đã rút / Eject
        appLog("canh ổ: \(watches.values.map { "\($0.drive.name)=\($0.disk ?? "?")" })")
        if watches.isEmpty {
            timer?.invalidate(); timer = nil
            if let i = item { NSStatusBar.system.removeStatusItem(i) }
            item = nil
            return
        }
        if item == nil {
            let i = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            let m = NSMenu()
            m.delegate = self
            i.menu = m
            item = i
        }
        if timer == nil {
            lastTick = Date()
            // đọc bộ đếm ghi của ổ mỗi giây: rất nhẹ, chỉ chạy khi có ổ cắm ngoài
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
            timer?.tolerance = 0.3
        }
        updateIcon()
    }

    /// Đợt chuyển từ 20 MB trở lên mới hiện thẻ (mở vài file nhỏ thì không làm phiền)
    private let showAfter: Int64 = 20 * 1024 * 1024

    private func tick() {
        let now = Date()
        let dt = max(0.2, now.timeIntervalSince(lastTick))
        lastTick = now
        var needSync = false
        for (k, var w) in watches {
            let io = DriveEject.ioBytes(w.disk)
            let dw = max(0, io.write - w.lastBytes), dr = max(0, io.read - w.lastRead)
            w.rate = Double(dw) / dt
            w.readRate = Double(dr) / dt
            w.lastBytes = io.write
            w.lastRead = io.read
            if dw > 0 || dr > 256 * 1024 {
                if dw > 0 { w.dirty = true }
                w.quietSince = nil
                w.burstWrite += dw
                w.burstRead += dr
                showBurst(&w)
            } else {
                if w.quietSince == nil { w.quietSince = now }
                let quiet = now.timeIntervalSince(w.quietSince!) >= 1.5
                if quiet && w.dirty {
                    needSync = true
                    if let t = w.task, t.state == .running, !t.dismissed {
                        t.update(nil, detail: "Đang đẩy dữ liệu xuống ổ… đừng rút")
                    }
                }
                if quiet && !w.dirty { endBurst(&w) }       // chỉ đọc, hoặc đã đẩy xong → kết thúc đợt
            }
            watches[k] = w
        }
        if needSync && !syncing {
            syncing = true
            DispatchQueue.global(qos: .utility).async {
                sync()                                    // đẩy dữ liệu trong bộ nhớ đệm xuống ổ
                DispatchQueue.main.async {
                    self.syncing = false
                    for (k, var w) in self.watches where w.dirty && w.quietSince != nil {
                        w.lastBytes = DriveEject.writtenBytes(w.disk)   // phần ghi do sync không tính là "ghi mới"
                        w.dirty = false
                        self.endBurst(&w)
                        self.watches[k] = w
                    }
                    self.updateIcon()
                }
            }
        }
        updateIcon()
    }

    private static func size(_ b: Int64) -> String { ByteCountFormatter.string(fromByteCount: b, countStyle: .file) }

    /// Đang chuyển dữ liệu: hiện / cập nhật thẻ "Đang ghi vào …"
    private func showBurst(_ w: inout Watch) {
        guard w.burstRead + w.burstWrite >= showAfter, !quiet.contains(w.drive.url.path) else { return }
        let writing = w.burstWrite > w.burstRead / 4
        let reading = w.burstRead > w.burstWrite / 4
        let title = writing && reading ? "Đang chuyển dữ liệu · \(w.drive.name)"
                  : writing ? "Đang ghi vào \(w.drive.name)" : "Đang đọc từ \(w.drive.name)"
        var parts: [String] = []
        if w.burstWrite > 0 { parts.append("Ghi \(Self.size(w.burstWrite))") }
        if w.burstRead > 0 { parts.append("Đọc \(Self.size(w.burstRead))") }
        let speed = w.rate + w.readRate
        let detail = parts.joined(separator: " · ") + (speed > 0 ? " · \(Self.size(Int64(speed)))/s" : " · đang đẩy xuống ổ…")
        doneCards.removeValue(forKey: w.drive.url.path)?.dismiss()   // đợt mới: bỏ thẻ "Xong" cũ
        if let t = w.task, t.state == .running {
            if !t.dismissed { t.update(nil, detail: detail, title: title) }   // bấm × thì để ẩn tới hết đợt
        } else {
            w.task = TaskProgress.start(title, detail: detail, value: nil, file: w.drive.url)
        }
    }

    /// Hết đợt chuyển: thẻ chuyển xanh "rút an toàn" kèm nút Eject
    private func endBurst(_ w: inout Watch) {
        defer { w.burstRead = 0; w.burstWrite = 0; w.task = nil }
        guard let t = w.task, t.state == .running, !t.dismissed else { return }
        let url = w.drive.url
        var parts: [String] = []
        if w.burstWrite > 0 { parts.append("đã ghi \(Self.size(w.burstWrite))") }
        if w.burstRead > 0 { parts.append("đã đọc \(Self.size(w.burstRead))") }
        t.update(1, detail: parts.joined(separator: " · ") + " · rút lúc này an toàn")
        t.finish("Xong · \(w.drive.name)", action: (title: "Eject", symbol: "eject", run: { DriveEject.ejectWhenIdle(url) }))
        doneCards[url.path] = t
    }

    private var safe: Bool { watches.values.allSatisfy { !$0.dirty } }

    private func updateIcon() {
        guard let b = item?.button else { return }
        let ok = safe
        let img = NSImage(systemSymbolName: ok ? "externaldrive.fill.badge.checkmark" : "externaldrive.fill.badge.exclamationmark",
                          accessibilityDescription: ok ? "Rút ổ an toàn" : "Ổ đang ghi")
        img?.isTemplate = true
        b.image = img
        b.contentTintColor = ok ? .systemGreen : .systemOrange
        let names = watches.values.map(\.drive.name).sorted().joined(separator: ", ")
        b.toolTip = ok ? "\(names): đã ghi xong, rút lúc này an toàn" : "\(names): đang ghi — đừng rút"
    }

    // MARK: Menu khi bấm biểu tượng

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for w in watches.values.sorted(by: { $0.drive.name < $1.drive.name }) {
            let head = NSMenuItem(title: w.drive.name, action: nil, keyEquivalent: "")
            head.isEnabled = false
            let img = NSWorkspace.shared.icon(forFile: w.drive.url.path)
            img.size = NSSize(width: 16, height: 16)
            head.image = img
            menu.addItem(head)
            let state: String
            if w.rate > 64 * 1024 {
                state = "🟠 Đang ghi \(ByteCountFormatter.string(fromByteCount: Int64(w.rate), countStyle: .file))/s — đừng rút"
            } else if w.dirty {
                state = "🟠 Vừa ghi xong, đang đẩy dữ liệu xuống ổ…"
            } else {
                state = "🟢 Đã ghi xong — rút lúc này an toàn"
            }
            add(menu, state)
            let apps = DriveEject.appsUsing(w.drive.url.path)
            if !apps.isEmpty { add(menu, "Đang mở file trên ổ: " + apps.joined(separator: ", ")) }
            let free = (try? w.drive.url.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity).flatMap { $0 }
            if let free { add(menu, "Còn trống \(ByteCountFormatter.string(fromByteCount: Int64(free), countStyle: .file))") }
            let busy = DriveEject.watching.contains(w.drive.url.path)
            let ej = NSMenuItem(title: busy ? "Đang chờ để Eject…" : "Eject khi ghi xong",
                                action: busy ? nil : #selector(eject(_:)), keyEquivalent: "")
            ej.target = self
            ej.representedObject = w.drive.url
            menu.addItem(ej)
            menu.addItem(.separator())
        }
        let s = NSMenuItem(title: "Tự Eject khi gập máy / máy ngủ", action: #selector(toggleSleep), keyEquivalent: "")
        s.target = self
        s.state = ejectOnSleep ? .on : .off
        menu.addItem(s)
        add(menu, "Xanh = rút được an toàn · Cam = đang ghi, đừng rút")
    }

    private func add(_ m: NSMenu, _ t: String) {
        let it = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        it.isEnabled = false
        m.addItem(it)
    }

    @objc private func eject(_ sender: NSMenuItem) {
        if let u = sender.representedObject as? URL { DriveEject.ejectWhenIdle(u) }
    }

    @objc private func toggleSleep() { ejectOnSleep.toggle() }

    @objc private func willSleep() {
        guard ejectOnSleep, !watches.isEmpty else { return }
        sync()
        for w in watches.values {
            do { try NSWorkspace.shared.unmountAndEjectDevice(at: w.drive.url); appLog("ngủ → eject \(w.drive.name)") }
            catch { appLog("ngủ → eject \(w.drive.name) lỗi: \(error.localizedDescription)") }
        }
    }
}

// MARK: - ⇧⌘E: một ổ → Eject khi ghi xong; nhiều ổ → bảng chọn

extension DriveEject {
    static func hotkey() {
        let drives = ExternalDrive.all()
        if drives.isEmpty { EjectList.shared.showEmpty(); return }
        if drives.count == 1 { ejectWhenIdle(drives[0].url); return }
        EjectList.shared.show(drives)
    }
}

final class EjectList {
    static let shared = EjectList()
    private var panel: CardPanel?
    private var monitor: Any?
    private var keys: Any?

    func showEmpty() {
        let t = TaskProgress.start("Không có ổ cắm ngoài nào", detail: "", value: nil, symbol: "externaldrive")
        t.finish("Không có ổ cắm ngoài nào")
    }

    /// `pick`: bấm ổ nào thì làm việc đó (mặc định: Eject khi ghi xong)
    func show(_ drives: [ExternalDrive], title: String = "Eject ổ nào?", symbol: String = "eject.fill",
              pick: ((ExternalDrive) -> Void)? = nil) {
        close()
        let p = CardPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .statusBar
        p.dragAnywhere = true
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let h = NSHostingView(rootView: EjectListView(drives: drives, title: title, symbol: symbol, pick: pick, close: { [weak self] in self?.close() }))
        p.contentView = h
        h.layoutSubtreeIfNeeded()
        let size = h.fittingSize
        let mouse = NSEvent.mouseLocation
        let vf = (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)?.visibleFrame ?? .zero
        p.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.midY - size.height / 2 + 100, width: size.width, height: size.height), display: true)
        p.orderFrontRegardless()
        p.makeKey()
        panel = p
        // bấm ra ngoài hoặc esc thì đóng
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in self?.close() }
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53, self?.panel != nil { self?.close(); return nil }
            return e
        }
    }

    func close() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        if let k = keys { NSEvent.removeMonitor(k) }
        monitor = nil; keys = nil
        panel?.orderOut(nil)
        panel = nil
    }
}

struct EjectListView: View {
    let drives: [ExternalDrive]
    var title = "Eject ổ nào?"
    var symbol = "eject.fill"
    var pick: ((ExternalDrive) -> Void)?
    let close: () -> Void
    @State private var ejected: Set<String> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 13, weight: .semibold))
                Spacer()
                Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)) }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            ForEach(drives, id: \.url) { d in
                HStack(spacing: 10) {
                    Image(nsImage: NSWorkspace.shared.icon(forFile: d.url.path)).resizable().frame(width: 28, height: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(d.name).font(.system(size: 12, weight: .medium))
                        Text("\(ByteCountFormatter.string(fromByteCount: d.total - d.free, countStyle: .file)) / \(ByteCountFormatter.string(fromByteCount: d.total, countStyle: .file))")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 16)
                    let done = ejected.contains(d.url.path)
                    Button {
                        if let pick { close(); pick(d); return }
                        ejected.insert(d.url.path)
                        DriveEject.ejectWhenIdle(d.url)
                        if ejected.count == drives.count { close() }
                    } label: {
                        Image(systemName: done ? "checkmark" : symbol)
                            .font(.system(size: 12, weight: .semibold))
                            .frame(width: 30, height: 26)
                            .background(Capsule().fill(done ? Color.green : Color.orange))
                            .foregroundStyle(.white)
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(done)
                    .help(pick == nil ? "Eject “\(d.name)” khi ghi xong" : "Chọn “\(d.name)”")
                }
                .padding(.vertical, 4)
            }
        }
        .padding(14)
        .frame(width: 300)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}
