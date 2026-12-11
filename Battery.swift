// Tab "Pin" trong bảng tiện ích (⇧⌘H): % pin, sạc, sức khỏe pin, app tốn năng lượng nhất,
// báo khi pin còn 20% / sạc tới 80%. Chỉ đọc số liệu khi tab đang mở; cảnh báo dùng thông báo của macOS
// (không hỏi liên tục) nên chạy nền gần như không tốn gì.

import SwiftUI
import AppKit
import IOKit
import IOKit.ps
import Darwin

@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func battResponsiblePid(_ pid: pid_t) -> pid_t

// MARK: - Đọc trạng thái pin

struct BatteryInfo {
    var present = false
    var percent = 0
    var onAC = false
    var charging = false
    var full = false
    var minutesLeft: Int?          // tới lúc cạn (đang xả) hoặc tới lúc đầy (đang sạc)
    var watts: Double?             // công suất đang vào / ra khỏi pin
    var adapterWatts: Int?
    var health: Double?            // dung lượng tối đa hiện tại / dung lượng gốc
    var maxCap = 0, designCap = 0
    var cycles: Int?
    var tempC: Double?

    static func read() -> BatteryInfo {
        var b = BatteryInfo()
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let d = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any],
                      (d[kIOPSTypeKey] as? String) == kIOPSInternalBatteryType else { continue }
                b.present = true
                let cur = d[kIOPSCurrentCapacityKey] as? Int ?? 0, mx = max(d[kIOPSMaxCapacityKey] as? Int ?? 100, 1)
                b.percent = Int((Double(cur) / Double(mx) * 100).rounded())
                b.onAC = (d[kIOPSPowerSourceStateKey] as? String) == kIOPSACPowerValue
                b.charging = d[kIOPSIsChargingKey] as? Bool ?? false
                b.full = d[kIOPSIsChargedKey] as? Bool ?? false
                let t = b.charging ? d[kIOPSTimeToFullChargeKey] as? Int : d[kIOPSTimeToEmptyKey] as? Int
                if let t, t > 0 { b.minutesLeft = t }
            }
        }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        if svc != 0 {
            defer { IOObjectRelease(svc) }
            var props: Unmanaged<CFMutableDictionary>?
            if IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, 0) == KERN_SUCCESS,
               let p = props?.takeRetainedValue() as? [String: Any] {
                func int(_ k: String) -> Int? { (p[k] as? NSNumber)?.intValue }
                b.maxCap = int("AppleRawMaxCapacity") ?? 0
                b.designCap = int("DesignCapacity") ?? 0
                if b.maxCap > 0, b.designCap > 0 { b.health = Double(b.maxCap) / Double(b.designCap) }
                b.cycles = int("CycleCount")
                if let t = int("Temperature"), t > 0 { b.tempC = Double(t) / 100 }
                if let v = int("Voltage"), let a = (p["Amperage"] as? NSNumber)?.int64Value, a != 0 {
                    b.watts = Double(v) * Double(Int16(truncatingIfNeeded: a)) / 1_000_000
                }
                if let ad = p["AdapterDetails"] as? [String: Any], let w = (ad["Watts"] as? NSNumber)?.intValue, w > 0 {
                    b.adapterWatts = w
                }
            }
        }
        return b
    }
}

// MARK: - Năng lượng từng app (CPU, đo bằng bộ đếm năng lượng của macOS, không cần quyền admin)

struct EnergyApp: Identifiable {
    let id: pid_t
    let name: String
    let icon: NSImage?
    let mW: Double
    let canQuit: Bool
}

final class BatteryModel: ObservableObject {
    @Published var info = BatteryInfo()
    @Published var apps: [EnergyApp] = []
    private var timer: Timer?
    private var last: [pid_t: UInt64] = [:]
    private var lastAt = Date()
    private var smooth: [pid_t: Double] = [:]

    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 1
    }

    func stop() {
        timer?.invalidate(); timer = nil
        last = [:]; smooth = [:]
    }

    private func refresh() {
        DispatchQueue.global(qos: .utility).async { [weak self] in
            guard let self else { return }
            let b = BatteryInfo.read()
            let snap = Self.energySnapshot()
            DispatchQueue.main.async { self.apply(b, snap) }
        }
    }

    private func apply(_ b: BatteryInfo, _ snap: [pid_t: UInt64]) {
        info = b
        let now = Date(), dt = now.timeIntervalSince(lastAt)
        defer { last = snap; lastAt = now }
        guard !last.isEmpty, dt > 0.5 else { return }
        var byApp: [pid_t: Double] = [:]
        for (p, e) in snap {
            guard let o = last[p], e >= o else { continue }
            let r = battResponsiblePid(p)
            byApp[r > 1 ? r : p, default: 0] += Double(e - o) / 1_000_000 / dt   // nJ/s → mW
        }
        var next: [pid_t: Double] = [:]
        for (p, v) in byApp { next[p] = smooth[p].map { $0 * 0.5 + v * 0.5 } ?? v }   // làm mượt cho đỡ nhảy
        smooth = next
        apps = next.sorted { $0.value > $1.value }.prefix(5).compactMap { p, v in
            guard v >= 0.5 else { return nil }
            let app = NSRunningApplication(processIdentifier: p)
            var name = app?.localizedName
            if name == nil {
                var buf = [CChar](repeating: 0, count: 256)
                if proc_name(p, &buf, 256) > 0 { name = String(cString: buf) }
            }
            guard let name else { return nil }
            return EnergyApp(id: p, name: name, icon: app?.icon, mW: v,
                             canQuit: app?.activationPolicy == .regular && p != getpid())
        }
    }

    private static func energySnapshot() -> [pid_t: UInt64] {
        var pids = [pid_t](repeating: 0, count: 4096)
        let c = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        var out: [pid_t: UInt64] = [:]
        for p in pids.prefix(max(0, c)) where p > 0 {
            var r = rusage_info_v6()
            let ok = withUnsafeMutablePointer(to: &r) {
                $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(p, RUSAGE_INFO_V6, $0) }
            }
            if ok == 0 { out[p] = r.ri_energy_nj }
        }
        return out
    }

    func quit(_ a: EnergyApp) {
        NSRunningApplication(processIdentifier: a.id)?.terminate()
        apps.removeAll { $0.id == a.id }
    }
}

// MARK: - Theo dõi pin chạy nền: cảnh báo 20% / 80%, báo cho ClipStack biết đang chạy pin

final class BatteryWatch {
    static let shared = BatteryWatch()
    private(set) var onBattery = false
    var onPowerChange: [(Bool) -> Void] = []
    private var lowShown = false, highShown = false
    private var source: CFRunLoopSource?

    var lowAlert: Bool {
        get { UserDefaults.standard.object(forKey: "battLowAlert") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "battLowAlert") }
    }
    var highAlert: Bool {
        get { UserDefaults.standard.object(forKey: "battHighAlert") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "battHighAlert") }
    }

    func start() {
        guard source == nil else { return }
        // macOS tự gọi khi có thay đổi về pin/nguồn điện — không cần hỏi định kỳ
        source = IOPSNotificationCreateRunLoopSource({ _ in
            DispatchQueue.main.async { BatteryWatch.shared.update() }
        }, nil)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode) }
        update()
    }

    private func update() {
        let b = BatteryInfo.read()
        guard b.present else { return }
        let nowBattery = !b.onAC
        if nowBattery != onBattery {
            onBattery = nowBattery
            onPowerChange.forEach { $0(nowBattery) }
        }
        // pin yếu
        if !b.onAC && b.percent <= 20 {
            if !lowShown && lowAlert {
                lowShown = true
                NSSound(named: "Funk")?.play()
                HUD.shared.show("🪫 Pin còn \(b.percent)% — nên cắm sạc", color: .systemRed, for: 4)
            }
        } else if b.onAC || b.percent > 25 { lowShown = false }
        // sạc tới 80%
        if b.onAC && b.charging && b.percent >= 80 {
            if !highShown && highAlert {
                highShown = true
                NSSound(named: "Glass")?.play()
                HUD.shared.show("🔋 Pin đã \(b.percent)% — rút sạc được rồi cho pin bền", color: .systemGreen, for: 4)
            }
        } else if !b.onAC || b.percent < 75 { highShown = false }
    }
}

// MARK: - Giao diện

struct BatterySection: View {
    @ObservedObject var m: BatteryModel
    @State private var lowAlert = BatteryWatch.shared.lowAlert
    @State private var highAlert = BatteryWatch.shared.highAlert

    var body: some View {
        let b = m.info
        VStack(alignment: .leading, spacing: 8) {
            if !b.present {
                Text("Máy này không có pin").font(.system(size: 12)).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity).padding(.vertical, 30)
            } else {
                header(b)
                HStack(spacing: 6) {
                    tile(b.health.map { "\(Int(($0 * 100).rounded()))%" } ?? "—", "Còn so với mới",
                         color: (b.health ?? 1) < 0.8 ? .orange : .primary,
                         help: "Dung lượng tối đa hiện tại \(b.maxCap) mAh / gốc \(b.designCap) mAh")
                    tile(b.cycles.map { "\($0)" } ?? "—", "Lần sạc",
                         help: "Số chu kỳ sạc. Pin Mac thường bền khoảng 1000 chu kỳ")
                    tile(b.tempC.map { String(format: "%.0f°C", $0) } ?? "—", "Nhiệt độ",
                         color: (b.tempC ?? 0) > 40 ? .orange : .primary, help: "Nhiệt độ pin")
                }
                Divider().opacity(0.5)
                Text("TỐN NĂNG LƯỢNG NHẤT").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                VStack(spacing: 4) {
                    if m.apps.isEmpty {
                        Text("Đang đo…").font(.system(size: 11)).foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading).frame(height: 20)
                    }
                    let top = max(m.apps.first?.mW ?? 1, 1)
                    ForEach(m.apps) { a in appRow(a, top: top) }
                }
                .frame(height: 112, alignment: .top)
                Divider().opacity(0.5)
                Toggle("Báo khi pin còn 20%", isOn: $lowAlert)
                    .onChange(of: lowAlert) { _, v in BatteryWatch.shared.lowAlert = v }
                Toggle("Báo khi sạc tới 80% (để rút sạc)", isOn: $highAlert)
                    .onChange(of: highAlert) { _, v in BatteryWatch.shared.highAlert = v }
            }
        }
        .toggleStyle(.switch).controlSize(.mini).font(.system(size: 11))
        .frame(height: 330, alignment: .top)
    }

    private func header(_ b: BatteryInfo) -> some View {
        let color: Color = b.percent <= 20 && !b.onAC ? .red : (b.charging || b.onAC ? .green : .primary)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("\(b.percent)%").font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                VStack(alignment: .leading, spacing: 1) {
                    Text(statusText(b)).font(.system(size: 12, weight: .medium))
                    if let w = powerText(b) {
                        Text(w).font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                    }
                }
                Spacer(minLength: 0)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule().fill(color.opacity(0.8)).frame(width: g.size.width * CGFloat(b.percent) / 100)
                    Rectangle().fill(Color.primary.opacity(0.35)).frame(width: 1)
                        .offset(x: g.size.width * 0.8)          // vạch 80%
                }
            }
            .frame(height: 6)
        }
    }

    private func statusText(_ b: BatteryInfo) -> String {
        let t = b.minutesLeft.map { $0 >= 60 ? "\($0 / 60)g\(String(format: "%02d", $0 % 60))" : "\($0) phút" }
        if b.charging { return "Đang sạc" + (t.map { " · đầy sau \($0)" } ?? "") }
        if b.onAC { return b.full ? "Đã đầy · đang cắm sạc" : "Đang cắm sạc · tạm ngừng sạc" }
        return "Dùng pin" + (t.map { " · còn \($0)" } ?? "")
    }

    private func powerText(_ b: BatteryInfo) -> String? {
        var parts: [String] = []
        if let w = b.watts, abs(w) >= 0.1 {
            parts.append(w > 0 ? String(format: "Sạc vào %.1f W", w) : String(format: "Máy đang dùng %.1f W", -w))
        }
        if b.onAC, let a = b.adapterWatts { parts.append("bộ sạc \(a) W") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private func tile(_ v: String, _ label: String, color: Color = .primary, help: String) -> some View {
        VStack(spacing: 1) {
            Text(v).font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit().foregroundStyle(color)
            Text(label).font(.system(size: 9)).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 6)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
        .help(help)
    }

    private func appRow(_ a: EnergyApp, top: Double) -> some View {
        HStack(spacing: 6) {
            Group {
                if let i = a.icon { Image(nsImage: i).resizable() }
                else { Image(systemName: "gearshape").resizable().foregroundStyle(.secondary).padding(2) }
            }
            .frame(width: 16, height: 16)
            Text(a.name).font(.system(size: 11)).lineLimit(1)
            Spacer(minLength: 4)
            Capsule().fill(Color.orange.opacity(0.7))
                .frame(width: max(3, 50 * CGFloat(a.mW / top)), height: 4)
            Text(a.mW >= 1000 ? String(format: "%.1f W", a.mW / 1000) : String(format: "%.0f mW", a.mW))
                .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                .frame(width: 48, alignment: .trailing)
            if a.canQuit {
                Button { m.quit(a) } label: {
                    Image(systemName: "xmark.circle.fill").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain).help("Thoát \(a.name)")
            } else {
                Color.clear.frame(width: 11, height: 11)
            }
        }
        .frame(height: 19)
    }
}
