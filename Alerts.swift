// Cảnh báo quá tải: CPU ≥ 90%, RAM ≥ 90%, ổ đĩa ≥ 95% → hiện khung cảnh báo trên đầu màn hình.
// Chạy ngầm cả khi bảng ⇧⌘H đang tắt.

import AppKit
import SwiftUI

enum AlertKind: String, CaseIterable {
    case cpu, ram, disk

    var threshold: Double { self == .disk ? 95 : 90 }
    /// Số lần đo liên tiếp (mỗi lần 2 giây) phải vượt ngưỡng mới báo, để không báo khi chỉ vọt lên chốc lát
    var needed: Int {
        switch self {
        case .cpu: return 5    // ~10 giây
        case .ram: return 3    // ~6 giây
        case .disk: return 1
        }
    }
}

struct ActiveAlert: Identifiable, Equatable {
    let kind: AlertKind
    var title: String
    var detail: String
    var id: String { kind.rawValue }
}

final class AlertCenter: ObservableObject {
    @Published var active: [ActiveAlert] = []
    var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "alertsOn") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "alertsOn"); if !newValue { active = [] } }
    }
    private var overCount: [AlertKind: Int] = [:]
    private var dismissed = Set<AlertKind>()   // đã bấm ✕: chỉ báo lại khi đã hạ xuống rồi vượt lên lần nữa

    func evaluate(_ s: SysStats) {
        guard enabled else { return }
        check(.cpu, value: s.cpu,
              title: String(format: "CPU đang dùng %.0f%%", s.cpu),
              detail: "Quá 90% hơn 10 giây")
        check(.ram, value: s.memPct,
              title: String(format: "RAM đang dùng %.0f%%", s.memPct),
              detail: "\(formatBytes(s.memUsed)) / \(formatBytes(s.memTotal))")
        if s.diskUsed > 0 {
            check(.disk, value: s.diskPct,
                  title: String(format: "Ổ đĩa đã đầy %.0f%%", s.diskPct),
                  detail: "Chỉ còn \(formatBytes(s.diskTotal - s.diskUsed)) trống")
        }
    }

    private func check(_ k: AlertKind, value: Double, title: String, detail: String) {
        if value >= k.threshold {
            overCount[k, default: 0] += 1
            if let i = active.firstIndex(where: { $0.kind == k }) {
                // đang hiện: chỉ cập nhật khi số thay đổi, đỡ vẽ lại vô ích
                if active[i].title != title || active[i].detail != detail {
                    active[i].title = title
                    active[i].detail = detail
                }
            } else if overCount[k]! >= k.needed && !dismissed.contains(k) {
                active.append(ActiveAlert(kind: k, title: title, detail: detail))
                NSSound(named: "Funk")?.play()
                appLog("alert \(k.rawValue): \(title)")
            }
        } else if value < k.threshold - 3 {     // hạ hẳn xuống mới coi là hết (tránh nhấp nháy quanh ngưỡng)
            overCount[k] = 0
            dismissed.remove(k)
            active.removeAll { $0.kind == k }
        }
    }

    /// Chỉ để kiểm tra giao diện (mở app với --test-alert)
    func showTest() {
        active = [ActiveAlert(kind: .cpu, title: "CPU đang dùng 96%", detail: "Quá 90% hơn 10 giây"),
                  ActiveAlert(kind: .disk, title: "Ổ đĩa đã đầy 97%", detail: "Chỉ còn 6.8 GB trống")]
    }

    func dismiss(_ k: AlertKind) {
        dismissed.insert(k)
        active.removeAll { $0.kind == k }
    }
}

struct AlertBannerView: View {
    @ObservedObject var center: AlertCenter
    let onOpen: (AlertKind) -> Void

    var body: some View {
        VStack(spacing: 8) {
            ForEach(center.active) { a in
                HStack(spacing: 12) {
                    Image(systemName: icon(a.kind))
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(Circle().fill(Color.red.gradient))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("⚠️ " + a.title).font(.system(size: 13, weight: .bold))
                        Text(a.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                    }
                    Spacer(minLength: 8)
                    Button(a.kind == .disk ? "Dọn ổ đĩa" : "Xem tiến trình") { onOpen(a.kind) }
                        .controlSize(.small)
                    CircleButton(symbol: "xmark", help: "Ẩn cảnh báo này") { center.dismiss(a.kind) }
                }
                .padding(12)
                .frame(width: 380)
                .background(VisualEffect())
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.red.opacity(0.6), lineWidth: 1.5))
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(10)   // chỗ cho bóng đổ
        .fixedSize()
        .animation(.spring(duration: 0.35), value: center.active)
    }

    private func icon(_ k: AlertKind) -> String {
        switch k {
        case .cpu: return "cpu"
        case .ram: return "memorychip"
        case .disk: return "internaldrive"
        }
    }
}

final class AlertBannerController {
    let center = AlertCenter()
    private let panel: NSPanel
    private let host: NSHostingController<AlertBannerView>
    private var sub: Any?

    init(onOpen: @escaping (AlertKind) -> Void) {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 400, height: 80),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        host = NSHostingController(rootView: AlertBannerView(center: center, onOpen: onOpen))
        host.sizingOptions = []
        panel.contentView = host.view
        // Chỉ sắp xếp lại khung khi số cảnh báo thay đổi; đợi SwiftUI vẽ xong mới đo kích thước
        sub = center.$active.map(\.count).removeDuplicates().sink { [weak self] n in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self?.update(empty: n == 0) }
        }
    }

    private func update(empty: Bool) {
        guard !empty else { panel.orderOut(nil); return }
        // Giữa mép trên của màn hình đang có chuột, ngay dưới thanh menu
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        guard let vf = screen?.visibleFrame else { return }
        let size = host.sizeThatFits(in: NSSize(width: 2000, height: 2000))
        panel.setFrame(NSRect(x: vf.midX - size.width / 2, y: vf.maxY - size.height,
                              width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}
