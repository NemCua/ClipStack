// Bảng theo dõi hệ thống: CPU / RAM ở góc trên bên phải, theo bạn qua mọi màn hình Desktop (Space)

import AppKit
import SwiftUI
import Darwin

// MARK: - Đọc số liệu

struct ProcInfo: Identifiable {
    let pid: Int
    let name: String
    let cpu: Double     // % (có thể > 100 nếu dùng nhiều nhân)
    let memBytes: UInt64
    var id: Int { pid }
}

struct OpenPort: Hashable {
    let port: Int
    let isPublic: Bool   // nghe trên mọi địa chỉ (* / 0.0.0.0) → máy khác trong mạng có thể truy cập
}

struct PortProc: Identifiable {
    let pid: Int
    let name: String
    let ports: [OpenPort]
    let cpu: Double
    let memBytes: UInt64
    var id: Int { pid }
}

final class SysStats: ObservableObject {
    // Không dùng @Published: chỉ báo giao diện vẽ lại khi bảng đang hiện (đỡ tốn CPU khi chạy ngầm)
    var visible = false { didSet { if visible { objectWillChange.send() } } }
    var cpu: Double = 0
    var memUsed: UInt64 = 0
    let memTotal = ProcessInfo.processInfo.physicalMemory
    var diskUsed: UInt64 = 0
    var diskTotal: UInt64 = 1
    var onTick: (() -> Void)?
    private var tickCount = 0
    var memPct: Double { Double(memUsed) / Double(memTotal) * 100 }
    var diskPct: Double { Double(diskUsed) / Double(max(diskTotal, 1)) * 100 }
    @Published var topCPU: [ProcInfo] = []
    @Published var topMem: [ProcInfo] = []
    @Published var ports: [PortProc] = []
    @Published var portsLoaded = false
    var wantPorts = false { didSet { if wantPorts && wantProcs { loadProcs() } } }

    var wantProcs = false { didSet { if wantProcs { loadProcs() } } }
    private var prevTicks: (user: UInt64, sys: UInt64, idle: UInt64, nice: UInt64)?
    private var timer: Timer?
    private var loading = false

    func start() {
        guard timer == nil else { return }
        tick()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = 0.5   // cho máy gộp lần thức dậy, đỡ tốn pin
    }

    func stop() { timer?.invalidate(); timer = nil }

    private func tick() {
        if let c = readCPU() { cpu = c }
        memUsed = readMem()
        if tickCount % 15 == 0 { readDisk() }   // ổ đĩa đổi chậm: ~30 giây đọc một lần
        tickCount += 1
        if wantProcs { loadProcs() }
        if visible { objectWillChange.send() }
        onTick?()
    }

    /// Giống Finder: phần "trống" tính cả dung lượng macOS có thể tự dọn (purgeable)
    private func readDisk() {
        let keys: Set<URLResourceKey> = [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]
        guard let v = try? URL(fileURLWithPath: "/").resourceValues(forKeys: keys),
              let total = v.volumeTotalCapacity, let free = v.volumeAvailableCapacityForImportantUsage else { return }
        diskTotal = UInt64(total)
        diskUsed = UInt64(max(0, Int64(total) - free))
    }

    private func readCPU() -> Double? {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return nil }
        let t = (user: UInt64(info.cpu_ticks.0), sys: UInt64(info.cpu_ticks.1),
                 idle: UInt64(info.cpu_ticks.2), nice: UInt64(info.cpu_ticks.3))
        defer { prevTicks = t }
        guard let p = prevTicks else { return nil }
        let busy = Double((t.user &- p.user) &+ (t.sys &- p.sys) &+ (t.nice &- p.nice))
        let total = busy + Double(t.idle &- p.idle)
        return total > 0 ? busy / total * 100 : 0
    }

    private func readMem() -> UInt64 {
        var vm = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let r = withUnsafeMutablePointer(to: &vm) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard r == KERN_SUCCESS else { return memUsed }
        let page = UInt64(vm_kernel_page_size)
        // Giống "Memory Used" của Activity Monitor: App Memory + Wired + Compressed
        let app = UInt64(vm.internal_page_count) &- UInt64(vm.purgeable_count)
        return (app + UInt64(vm.wire_count) + UInt64(vm.compressor_page_count)) * page
    }

    private func loadProcs() {
        guard !loading else { return }
        loading = true
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let procs = Self.runPS()
            let byCPU = Array(procs.sorted { $0.cpu > $1.cpu }.prefix(20))
            let byMem = Array(procs.sorted { $0.memBytes > $1.memBytes }.prefix(20))
            let wantPorts = self?.wantPorts ?? false
            var portList: [PortProc]? = nil
            if wantPorts {
                let byPid = Dictionary(procs.map { ($0.pid, $0) }, uniquingKeysWith: { a, _ in a })
                portList = Self.runLsof().map { pid, v in
                    let p = byPid[pid]
                    return PortProc(pid: pid, name: p?.name ?? v.name, ports: v.ports,
                                    cpu: p?.cpu ?? 0, memBytes: p?.memBytes ?? 0)
                }
                .sorted { ($0.ports.first?.port ?? 0) < ($1.ports.first?.port ?? 0) }
            }
            DispatchQueue.main.async {
                self?.topCPU = byCPU
                self?.topMem = byMem
                if let portList { self?.ports = portList; self?.portsLoaded = true }
                self?.loading = false
            }
        }
    }

    /// Các cổng TCP đang LISTEN. Không cần sudo nên chỉ thấy tiến trình của tài khoản bạn
    /// (dev server, database…), không thấy dịch vụ hệ thống chạy bằng root.
    static func runLsof() -> [Int: (name: String, ports: [OpenPort])] {
        guard let out = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpcn"]) else { return [:] }
        var result: [Int: (name: String, ports: [OpenPort])] = [:]
        var pid = 0, name = ""
        for line in out.split(separator: "\n") {
            guard let tag = line.first else { continue }
            let val = String(line.dropFirst())
            switch tag {
            case "p": pid = Int(val) ?? 0
            case "c": name = val
            case "n":
                guard let colon = val.lastIndex(of: ":"), let port = Int(val[val.index(after: colon)...]) else { continue }
                let host = String(val[..<colon])
                let isPublic = host == "*" || host == "0.0.0.0" || host == "[::]"
                var entry = result[pid] ?? (name, [])
                if let i = entry.ports.firstIndex(where: { $0.port == port }) {
                    if isPublic && !entry.ports[i].isPublic { entry.ports[i] = OpenPort(port: port, isPublic: true) }
                } else {
                    entry.ports.append(OpenPort(port: port, isPublic: isPublic))
                }
                entry.ports.sort { $0.port < $1.port }
                result[pid] = entry
            default: break
            }
        }
        return result
    }

    private static func run(_ path: String, _ args: [String]) -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = args
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return String(data: data, encoding: .utf8)
    }

    private static func runPS() -> [ProcInfo] {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/ps")
        p.arguments = ["-Aceo", "pid=,pcpu=,rss=,comm="]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard let out = String(data: data, encoding: .utf8) else { return [] }
        return out.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: " ", maxSplits: 3, omittingEmptySubsequences: true)
            guard parts.count == 4, let pid = Int(parts[0]), let cpu = Double(parts[1]), let rss = UInt64(parts[2])
            else { return nil }
            return ProcInfo(pid: pid, name: String(parts[3]), cpu: cpu, memBytes: rss * 1024)
        }
    }
}

func formatBytes(_ b: UInt64) -> String {
    let gb = Double(b) / 1_073_741_824
    if gb >= 1 { return String(format: "%.1f GB", gb) }
    return String(format: "%.0f MB", Double(b) / 1_048_576)
}

func loadColor(_ pct: Double) -> Color {
    pct < 50 ? .green : (pct < 80 ? .orange : .red)
}

// MARK: - Giao diện

enum MonitorMode { case compact, expanded, minimized }
enum MonitorTab { case system, timer, calendar, battery }
enum ProcSort: String, CaseIterable { case cpu = "Tốn CPU", ram = "Tốn RAM", ports = "Cổng mở" }

final class MonitorVM: ObservableObject {
    @Published var mode: MonitorMode = .compact
    @Published var sort: ProcSort = .cpu
    @Published var tab: MonitorTab = .system
}

struct CircleButton: View {
    let symbol: String
    let help: String
    let action: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.primary.opacity(hover ? 0.2 : 0.08)))
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(help)
    }
}

struct MeterRow: View {
    let label: String
    let pct: Double
    let detail: String
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(label).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
                Spacer()
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary)
                Text(String(format: "%.0f%%", pct))
                    .font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                    .frame(width: 42, alignment: .trailing)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(loadColor(pct))
                        .frame(width: max(4, g.size.width * min(pct, 100) / 100))
                }
            }
            .frame(height: 5)
        }
    }
}

struct MonitorView: View {
    @ObservedObject var stats: SysStats
    @ObservedObject var vm: MonitorVM
    @ObservedObject var timer: TimerModel
    @ObservedObject var alarm: TimerAlarm
    var battery = BatteryModel()
    var setTab: (MonitorTab) -> Void = { _ in }
    let setMode: (MonitorMode) -> Void
    let onClose: () -> Void
    var onDrag: (Bool) -> Void = { _ in }   // false: đang kéo, true: thả ra
    var onStop: (PortProc) -> Void = { _ in }

    private var dragGesture: some Gesture {
        DragGesture(minimumDistance: 3, coordinateSpace: .global)
            .onChanged { _ in onDrag(false) }
            .onEnded { _ in onDrag(true) }
    }

    var body: some View {
        Group {
            if vm.mode == .minimized { bubble } else { card }
        }
        .fixedSize()
    }

    // Vòng tròn nhỏ khi thu nhỏ: viền là CPU, bấm vào để mở lại
    private var bubble: some View {
        Group {
            if timer.running || timer.paused { timerBubble } else { cpuBubble }
        }
        .frame(width: 40, height: 40)
        .contentShape(Circle())
        .gesture(dragGesture)
        .onTapGesture { setMode(.compact) }
    }

    // Vòng tròn khi đang hẹn giờ: viền là thời gian còn lại
    private var timerBubble: some View {
        ZStack {
            Circle().fill(.clear).background(VisualEffect().clipShape(Circle()))
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 3).padding(4)
            Circle().trim(from: 0, to: 1 - timer.progress)
                .stroke(timer.paused ? Color.orange : Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(4)
            let l = timer.left
            Text(l >= 60 ? "\(Int((l / 60).rounded(.up)))p" : "\(Int(l.rounded(.up)))s")
                .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .help("Hẹn giờ còn \(TimerModel.fmt(timer.left)) · bấm để mở lại, kéo để di chuyển")
    }

    private var cpuBubble: some View {
        ZStack {
            Circle().fill(.clear).background(VisualEffect().clipShape(Circle()))
            Circle().stroke(Color.primary.opacity(0.12), lineWidth: 3).padding(4)
            Circle().trim(from: 0, to: min(stats.cpu, 100) / 100)
                .stroke(loadColor(stats.cpu), style: StrokeStyle(lineWidth: 3, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .padding(4)
            Text(String(format: "%.0f", stats.cpu))
                .font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
        }
        .help("CPU \(Int(stats.cpu))% · bấm để mở lại, kéo để di chuyển")
    }

    private var procList: some View {
        let list = vm.sort == .cpu ? stats.topCPU : stats.topMem
        return VStack(spacing: 3) {
            if list.isEmpty { Text("Đang tải…").font(.system(size: 11)).foregroundStyle(.secondary) }
            ForEach(list) { p in
                HStack {
                    Text(p.name).font(.system(size: 11)).lineLimit(1).truncationMode(.middle)
                    Spacer(minLength: 8)
                    Text(vm.sort == .cpu ? String(format: "%.1f%%", p.cpu) : formatBytes(p.memBytes))
                        .font(.system(size: 11, weight: .medium)).monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var portList: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !stats.portsLoaded {
                Text("Đang tải…").font(.system(size: 11)).foregroundStyle(.secondary)
            } else if stats.ports.isEmpty {
                Text("Không có server nào đang mở cổng.").font(.system(size: 11)).foregroundStyle(.secondary)
            }
            ForEach(stats.ports) { p in
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(p.name).font(.system(size: 11, weight: .semibold)).lineLimit(1).truncationMode(.middle)
                        Text("\(p.pid)").font(.system(size: 9)).foregroundStyle(.tertiary)
                        Spacer(minLength: 4)
                        Text(String(format: "%.1f%%", p.cpu))
                            .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                        Text(formatBytes(p.memBytes))
                            .font(.system(size: 10, weight: .medium)).monospacedDigit().foregroundStyle(.secondary)
                            .frame(minWidth: 46, alignment: .trailing)
                        CircleButton(symbol: "stop.fill", help: "Dừng tiến trình này") { onStop(p) }
                    }
                    HStack(spacing: 4) {
                        ForEach(p.ports, id: \.self) { port in
                            Text(":\(port.port)")
                                .font(.system(size: 10, weight: .medium, design: .monospaced))
                                .padding(.horizontal, 5).padding(.vertical, 1)
                                .background(Capsule().fill((port.isPublic ? Color.orange : Color.blue).opacity(0.18)))
                                .onTapGesture {
                                    if let u = URL(string: "http://localhost:\(port.port)") { NSWorkspace.shared.open(u) }
                                }
                                .help(port.isPublic ? "Mở với mọi máy trong mạng · bấm để mở trong trình duyệt"
                                                    : "Chỉ máy này truy cập được · bấm để mở trong trình duyệt")
                        }
                    }
                }
                Divider().opacity(0.5)
            }
        }
    }

    private func tabButton(_ tab: MonitorTab, _ icon: String, _ title: String, always: Bool = false) -> some View {
        Button { setTab(tab) } label: {
            HStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 10))
                if always {
                    Text(title).font(.system(size: 11, weight: .semibold)).monospacedDigit()
                }
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(Capsule().fill(vm.tab == tab ? Color.primary.opacity(0.14) : .clear))
            .foregroundStyle(vm.tab == tab ? .primary : .secondary)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(title)
    }

    private var card: some View {
        let memPct = Double(stats.memUsed) / Double(stats.memTotal) * 100
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 4) {
                tabButton(.system, "gauge.with.dots.needle.50percent", "Hệ thống")
                tabButton(.timer, "timer", timer.running || timer.paused ? TimerModel.fmt(timer.left) : "Hẹn giờ",
                          always: timer.running || timer.paused)
                tabButton(.calendar, "calendar", "Lịch")
                tabButton(.battery, "battery.75percent", "Pin")
                Spacer()
                if vm.tab == .system {
                    CircleButton(symbol: vm.mode == .expanded ? "chevron.up" : "chevron.down",
                                 help: vm.mode == .expanded ? "Thu gọn" : "Xem tiến trình") {
                        setMode(vm.mode == .expanded ? .compact : .expanded)
                    }
                }
                CircleButton(symbol: "minus", help: "Thu nhỏ thành vòng tròn") { setMode(.minimized) }
                CircleButton(symbol: "xmark", help: "Tắt") { onClose() }
            }
            if vm.tab == .timer {
                TimerSection(t: timer, alarm: alarm)
            } else if vm.tab == .calendar {
                CalendarSection()
            } else if vm.tab == .battery {
                BatterySection(m: battery)
            } else {
            MeterRow(label: "CPU", pct: stats.cpu, detail: "")
            MeterRow(label: "RAM", pct: memPct,
                     detail: "\(formatBytes(stats.memUsed)) / \(formatBytes(stats.memTotal))")
            MeterRow(label: "Ổ ĐĨA", pct: stats.diskPct,
                     detail: "còn \(formatBytes(stats.diskTotal - stats.diskUsed)) trống")
            }

            if vm.mode == .expanded && vm.tab == .system {
                Divider()
                Picker("", selection: $vm.sort) {
                    ForEach(ProcSort.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().controlSize(.small)
                ScrollView {
                    if vm.sort == .ports { portList } else { procList }
                }
                .frame(height: 220)
            }
        }
        .padding(12)
        .frame(width: vm.mode == .expanded && vm.tab == .system ? 330 : 270)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.1)))
        .contentShape(RoundedRectangle(cornerRadius: 14))
        .gesture(dragGesture)
    }
}

// MARK: - Cửa sổ nổi

final class MonitorController {
    let stats = SysStats()
    let vm = MonitorVM()
    let timer = TimerModel()
    let alarm = TimerAlarm()
    let battery = BatteryModel()
    private let panel: NSPanel
    private let host: NSHostingController<MonitorView>
    private var sortSub: Any?
    private(set) var alerts: AlertBannerController!

    init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 270, height: 100),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        // Đi theo qua mọi Desktop / Space và nổi trên app toàn màn hình
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        host = NSHostingController(rootView: MonitorView(stats: stats, vm: vm, timer: timer, alarm: alarm, setMode: { _ in }, onClose: {}))
        host.sizingOptions = []
        panel.contentView = host.view
        host.rootView = MonitorView(stats: stats, vm: vm, timer: timer, alarm: alarm, battery: battery,
                                    setTab: { [weak self] in self?.setTab($0) },
                                    setMode: { [weak self] in self?.setMode($0) },
                                    onClose: { [weak self] in self?.hide() },
                                    onDrag: { [weak self] in self?.drag(ended: $0) },
                                    onStop: { [weak self] in self?.stopProcess($0) })
        sortSub = vm.$sort.sink { [weak self] in self?.stats.wantPorts = ($0 == .ports) }
        alerts = AlertBannerController { [weak self] kind in
            switch kind {
            case .cpu: self?.showExpanded(sort: .cpu)
            case .ram: self?.showExpanded(sort: .ram)
            case .disk:
                if let u = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") { NSWorkspace.shared.open(u) }
            }
        }
        stats.onTick = { [weak self] in
            guard let self else { return }
            self.alerts.center.evaluate(self.stats)
        }
        alarm.onSnooze = { [weak self] m in self?.timer.snooze(minutes: m) }
        timer.onFinish = { [weak self] in
            guard let self else { return }
            if let c = self.timer.finishedClock {
                self.alarm.ring(title: "Báo thức " + c.formatted(date: .omitted, time: .shortened),
                                label: "Đến giờ rồi!")
            } else {
                self.alarm.ring(title: "Hết giờ!", label: "Đã hết \(TimerModel.fmt(self.timer.duration))")
            }
        }
        stats.start()   // luôn chạy ngầm để cảnh báo được cả khi bảng đang tắt
    }

    var isVisible: Bool { panel.isVisible }

    func toggle() { panel.isVisible ? hide() : show() }

    func show() {
        stats.visible = true
        timer.visible = true
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        panel.orderFrontRegardless()
        layout(on: screen)
        if vm.tab == .battery { battery.start() }
    }

    func hide() {
        panel.orderOut(nil)
        stats.visible = false
        timer.visible = false
        stats.wantProcs = false
        vm.mode = .compact
        battery.stop()
    }

    private func setTab(_ t: MonitorTab) {
        vm.tab = t
        if t == .battery { battery.start() } else { battery.stop() }   // chỉ đo pin khi đang xem tab Pin
        if vm.mode == .expanded && t != .system { vm.mode = .compact; stats.wantProcs = false }
        DispatchQueue.main.async { self.layout(on: self.panel.screen) }
    }

    /// Mở bảng ở thẻ hẹn giờ
    func showTimer() { showTab(.timer) }

    /// Mở bảng ở một thẻ (dùng cho nút "Mở ngay" trong cửa sổ Cách dùng)
    func showTab(_ t: MonitorTab) {
        if !panel.isVisible { show() }
        if vm.mode == .minimized { vm.mode = .compact }
        setTab(t)
    }

    private func setMode(_ m: MonitorMode) {
        vm.mode = m
        stats.wantProcs = (m == .expanded)
        DispatchQueue.main.async { self.layout(on: self.panel.screen) }
    }

    // Vị trí lưu theo góc trên-phải của bảng; chưa kéo lần nào thì nằm ở góc trên bên phải màn hình
    private var anchor: NSPoint? {
        get {
            let d = UserDefaults.standard
            guard d.object(forKey: "monAnchorX") != nil else { return nil }
            return NSPoint(x: d.double(forKey: "monAnchorX"), y: d.double(forKey: "monAnchorY"))
        }
        set {
            let d = UserDefaults.standard
            if let p = newValue { d.set(p.x, forKey: "monAnchorX"); d.set(p.y, forKey: "monAnchorY") }
            else { d.removeObject(forKey: "monAnchorX"); d.removeObject(forKey: "monAnchorY") }
        }
    }

    private var dragStartMouse: NSPoint?
    private var dragStartOrigin: NSPoint?

    private func drag(ended: Bool) {
        let m = NSEvent.mouseLocation
        if dragStartMouse == nil { dragStartMouse = m; dragStartOrigin = panel.frame.origin }
        guard let sm = dragStartMouse, let so = dragStartOrigin else { return }
        panel.setFrameOrigin(NSPoint(x: so.x + m.x - sm.x, y: so.y + m.y - sm.y))
        if ended {
            dragStartMouse = nil
            dragStartOrigin = nil
            anchor = NSPoint(x: panel.frame.maxX, y: panel.frame.maxY)
            layout(on: nil)  // kéo lố ra ngoài thì kéo về trong màn hình
        }
    }

    private func stopProcess(_ p: PortProc) {
        let ports = p.ports.map { ":\($0.port)" }.joined(separator: ", ")
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Dừng \(p.name)?"
        a.informativeText = "Tiến trình PID \(p.pid) đang mở cổng \(ports). Nó sẽ được yêu cầu tắt (SIGTERM); dữ liệu chưa lưu trong tiến trình đó có thể mất."
        a.addButton(withTitle: "Dừng")
        a.addButton(withTitle: "Hủy")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        if kill(pid_t(p.pid), SIGTERM) != 0 {
            let e = NSAlert()
            e.messageText = "Không dừng được \(p.name)"
            e.informativeText = String(cString: strerror(errno))
            e.runModal()
        }
        stats.wantPorts = true  // làm mới danh sách
    }

    func showExpanded(sort: ProcSort) {
        if !panel.isVisible { show() }
        vm.sort = sort
        setMode(.expanded)
    }

    func resetPosition() {
        anchor = nil
        if panel.isVisible { layout(on: panel.screen) }
    }

    private func layout(on screen: NSScreen?) {
        let size = host.sizeThatFits(in: NSSize(width: 2000, height: 2000))
        var corner: NSPoint
        let scr: NSScreen?
        if let a = anchor {
            scr = NSScreen.screens.first { NSPointInRect(NSPoint(x: a.x - 1, y: a.y - 1), $0.frame) }
                ?? screen ?? NSScreen.main
            corner = a
        } else {
            scr = screen ?? NSScreen.main
            guard let vf = scr?.visibleFrame else { return }
            corner = NSPoint(x: vf.maxX - 10, y: vf.maxY - 10)
        }
        guard let vf = scr?.visibleFrame else { return }
        var x = corner.x - size.width, y = corner.y - size.height
        x = min(max(x, vf.minX + 4), vf.maxX - size.width - 4)
        y = min(max(y, vf.minY + 4), vf.maxY - size.height - 4)
        panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true, animate: false)
    }
}
