// Thanh tiến trình dùng chung: nổi ở góc trên bên phải màn hình (dưới thanh menu, như thông báo macOS).
// Nhiều việc cùng lúc thì xếp chồng. Gọi được từ bất kỳ luồng nào.
//
// Cách dùng:
//   let t = TaskProgress.start("Đang chuyển sang PDF", detail: "bao-cao.docx", file: url)   // chưa biết bao lâu
//   t.update(0.4)                                  // 0...1 → hiện %
//   t.update(0.7, detail: "Trang 7/10")
//   t.finish("Đã tạo bao-cao.pdf")                 // xanh, tự ẩn sau 2 giây
//   t.fail("Không đọc được file")                  // đỏ, có nút ✕, tự ẩn sau 6 giây
//   TaskProgress.start("Đang tải", symbol: "arrow.down.circle", onCancel: { ... })   // × sẽ hủy việc
//   t.isCancelled                                  // vòng lặp tự kiểm tra để dừng sớm
//   t.finish("Đã ghi xong", action: (title: "Eject", symbol: "eject", run: { ... }))   // thẻ xong có thêm nút bấm, ở lại tới khi bấm nút / ×
// Nút −: thu cả chồng thẻ thành một viên nhỏ (bấm để mở lại). Nút ×: hủy (nếu việc hủy được) hoặc ẩn thẻ.

import AppKit
import SwiftUI

final class TaskProgress: ObservableObject, Identifiable {
    enum State { case running, done, failed }

    let id = UUID()
    @Published var title: String
    @Published var detail: String
    @Published var value: Double?          // nil = chưa biết bao lâu (vạch chạy qua lại)
    @Published var state = State.running
    let icon: NSImage?
    let symbol: String
    let onCancel: (() -> Void)?
    private(set) var isCancelled = false
    private(set) var dismissed = false
    @Published var actionTitle: String?
    private(set) var actionSymbol = ""
    private var action: (() -> Void)?
    var cancellable: Bool { onCancel != nil }

    private init(title: String, detail: String, value: Double?, icon: NSImage?, symbol: String, onCancel: (() -> Void)?) {
        self.title = title; self.detail = detail; self.value = value
        self.icon = icon; self.symbol = symbol; self.onCancel = onCancel
    }

    /// Bắt đầu một việc. `file`: hiện biểu tượng của file đó; không có thì dùng biểu tượng SF `symbol`.
    @discardableResult
    static func start(_ title: String, detail: String = "", value: Double? = nil, file: URL? = nil,
                      symbol: String = "gearshape.2", onCancel: (() -> Void)? = nil) -> TaskProgress {
        let icon = file.map { NSWorkspace.shared.icon(forFile: $0.path) }
        let t = TaskProgress(title: title, detail: detail, value: value, icon: icon, symbol: symbol, onCancel: onCancel)
        onMain { ProgressCard.shared.add(t) }
        return t
    }

    /// Cập nhật tiến độ 0...1 (nil: chuyển về chế độ chưa biết bao lâu)
    func update(_ value: Double?, detail: String? = nil, title: String? = nil) {
        onMain {
            guard self.state == .running else { return }
            self.value = value.map { min(1, max(0, $0)) }
            if let detail { self.detail = detail }
            if let title { self.title = title }
            ProgressCard.shared.relayout()
        }
    }

    /// Xong. `action`: thêm một nút bấm trên thẻ (ví dụ Eject); có nút thì thẻ ở lại `keep` giây (mặc định 12)
    func finish(_ message: String? = nil, action: (title: String, symbol: String, run: () -> Void)? = nil, keep: Double? = nil) {
        onMain {
            guard self.state == .running else { return }
            self.state = .done
            self.value = 1
            if let message { self.title = message }
            if let action { self.actionSymbol = action.symbol; self.action = action.run; self.actionTitle = action.title }
            // có nút (ví dụ Eject): thẻ ở lại tới khi bấm nút hoặc ×
            if let k = keep ?? (action == nil ? 2 : nil) { ProgressCard.shared.remove(self, after: k) }
            ProgressCard.shared.relayout()
        }
    }

    func fail(_ message: String) {
        onMain {
            guard self.state == .running else { return }
            self.state = .failed
            self.title = message
            ProgressCard.shared.remove(self, after: 6)
            ProgressCard.shared.relayout()
        }
    }

    /// Ẩn ngay (ví dụ người dùng bấm hủy)
    func dismiss() { onMain { self.dismissed = true; ProgressCard.shared.remove(self, after: 0) } }

    /// Bấm nút hành động trên thẻ
    func runAction() {
        let a = action
        action = nil
        dismiss()
        a?()
    }

    /// Nút ×: đang chạy mà hủy được thì hủy, còn lại chỉ ẩn thẻ
    func closePressed() {
        if state == .running, let c = onCancel, !isCancelled { isCancelled = true; c() }
        dismiss()
    }

    private static func onMain(_ f: @escaping () -> Void) { Thread.isMainThread ? f() : DispatchQueue.main.async(execute: f) }
    private func onMain(_ f: @escaping () -> Void) { Self.onMain(f) }
}

// MARK: - Ô nổi chứa các việc

final class ProgressCardModel: ObservableObject {
    @Published var tasks: [TaskProgress] = []
    @Published var minimized = false { didSet { ProgressCard.shared.relayout() } }
}

final class ProgressCard {
    static let shared = ProgressCard()
    let model = ProgressCardModel()
    private var panel: NSPanel?
    private var hosting: NSHostingView<ProgressStack>?

    func add(_ t: TaskProgress) {
        model.tasks.append(t)
        show()
    }

    func remove(_ t: TaskProgress, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            withAnimation(.easeOut(duration: 0.2)) { self.model.tasks.removeAll { $0.id == t.id } }
            if self.model.tasks.isEmpty {
                self.model.minimized = false
                self.panel?.orderOut(nil)
                self.panel = nil; self.hosting = nil     // không giữ cửa sổ khi không có việc
            } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { self.layout() }
            }
        }
    }

    /// Đổi chữ / số dòng → chỉnh lại cỡ ô
    func relayout() { DispatchQueue.main.async { self.layout() } }

    private func show() {
        if panel == nil {
            let p = CardPanel(contentRect: NSRect(x: 0, y: 0, width: 320, height: 80),
                              styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            p.dragAnywhere = true                         // kéo thẻ đi đâu cũng được, nhớ chỗ cho lần sau
            p.onMoved = { [weak p] in
                guard let f = p?.frame else { return }
                UserDefaults.standard.set([f.maxX, f.maxY], forKey: "progressCardCorner")
            }
            p.isOpaque = false
            p.backgroundColor = .clear
            p.hasShadow = true
            p.level = .statusBar
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            let h = NSHostingView(rootView: ProgressStack(m: model))
            p.contentView = h
            panel = p; hosting = h
        }
        layout()
        panel?.orderFrontRegardless()
    }

    /// Góc trên bên phải của màn hình đang có chuột; cao vừa đủ số việc
    private func layout() {
        guard let panel, let h = hosting else { return }
        h.layoutSubtreeIfNeeded()
        let size = h.fittingSize
        // chỗ người dùng đã kéo tới (giữ góc trên bên phải), không thì góc trên bên phải màn hình có chuột
        if let c = UserDefaults.standard.array(forKey: "progressCardCorner") as? [Double], c.count == 2,
           let vf = NSScreen.screens.first(where: { NSPointInRect(NSPoint(x: c[0] - 20, y: c[1] - 20), $0.frame) })?.visibleFrame {
            let x = min(max(c[0] - size.width, vf.minX), vf.maxX - size.width)
            let y = min(max(c[1] - size.height, vf.minY), vf.maxY - size.height)
            panel.setFrame(NSRect(x: x, y: y, width: size.width, height: size.height), display: true)
            return
        }
        let mouse = NSEvent.mouseLocation
        let screen = panel.isVisible ? (panel.screen ?? NSScreen.main)
                                     : (NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main)
        guard let vf = screen?.visibleFrame else { return }
        panel.setFrame(NSRect(x: vf.maxX - size.width - 16, y: vf.maxY - size.height - 12,
                              width: size.width, height: size.height), display: true)
    }
}

// MARK: - Giao diện

struct ProgressStack: View {
    @ObservedObject var m: ProgressCardModel
    var body: some View {
        Group {
            if m.minimized {
                MiniProgress(m: m)
            } else {
                VStack(spacing: 8) {
                    ForEach(m.tasks) { ProgressRow(t: $0, m: m).transition(.opacity.combined(with: .move(edge: .trailing))) }
                }
            }
        }
        .padding(2)
    }
}

/// Viên nhỏ khi bấm −: vòng tiến độ chung + số việc. Bấm để mở lại.
struct MiniProgress: View {
    @ObservedObject var m: ProgressCardModel
    var body: some View {
        let running = m.tasks.filter { $0.state == .running }
        let failed = m.tasks.contains { $0.state == .failed }
        let vals = running.compactMap(\.value)
        let overall: Double? = running.isEmpty ? 1 : (vals.count == running.count ? vals.reduce(0, +) / Double(vals.count) : nil)
        let tint: Color = failed ? .red : running.isEmpty ? .green : .accentColor
        Button { m.minimized = false } label: {
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.15), lineWidth: 3)
                    if let v = overall {
                        Circle().trim(from: 0, to: max(0.03, v)).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                    } else {
                        TimelineView(.animation) { tl in
                            Circle().trim(from: 0, to: 0.3).stroke(tint, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                                .rotationEffect(.degrees(tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1) * 360))
                        }
                    }
                }
                .frame(width: 18, height: 18)
                Text(running.isEmpty ? (failed ? "Có lỗi" : "Xong")
                     : "\(running.count) việc" + (overall.map { " · \(Int($0 * 100))%" } ?? ""))
                    .font(.system(size: 12, weight: .semibold)).monospacedDigit()
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(VisualEffect())
            .clipShape(Capsule())
            .overlay(Capsule().strokeBorder(Color.primary.opacity(0.1)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Mở rộng")
    }
}

struct ProgressRow: View {
    @ObservedObject var t: TaskProgress
    @ObservedObject var m: ProgressCardModel

    private var tint: Color {
        switch t.state { case .running: .accentColor; case .done: .green; case .failed: .red }
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack(alignment: .bottomTrailing) {
                if let i = t.icon {
                    Image(nsImage: i).resizable().frame(width: 34, height: 34)
                } else {
                    Image(systemName: t.symbol).font(.system(size: 18, weight: .medium)).foregroundStyle(tint)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.14)))
                }
                if t.state != .running {
                    Image(systemName: t.state == .done ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                        .font(.system(size: 15)).symbolRenderingMode(.palette)
                        .foregroundStyle(.white, tint)
                        .offset(x: 4, y: 4)
                }
            }
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Text(t.title).font(.system(size: 12, weight: .semibold)).lineLimit(2)
                    Spacer(minLength: 4)
                    if t.state == .running, let v = t.value {
                        Text("\(Int(v * 100))%").font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    small("minus", help: "Thu nhỏ") { m.minimized = true }
                    small("xmark", help: t.state != .running ? "Đóng" : t.cancellable ? "Hủy" : "Ẩn (việc vẫn chạy tiếp)") {
                        t.closePressed()
                    }
                }
                if !t.detail.isEmpty {
                    Text(t.detail).font(.system(size: 11)).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                if t.state != .failed {
                    HStack(spacing: 10) {
                        ProgressBar(value: t.state == .done ? 1 : t.value, tint: tint)
                        if let a = t.actionTitle {
                            Button { t.runAction() } label: {
                                Label(a, systemImage: t.actionSymbol).font(.system(size: 11, weight: .semibold))
                                    .padding(.horizontal, 10).padding(.vertical, 4)
                                    .background(Capsule().fill(Color.accentColor))
                                    .foregroundStyle(.white)
                                    .contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
        .padding(12)
        .frame(width: 320)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.1)))
    }
}

private func small(_ symbol: String, help: String, _ action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol).font(.system(size: 8, weight: .bold))
            .frame(width: 16, height: 16).background(Circle().fill(Color.primary.opacity(0.1)))
            .contentShape(Circle())
    }
    .buttonStyle(.plain).help(help)
}

/// Thanh dạng viên thuốc. value nil: một đoạn sáng chạy qua lại.
struct ProgressBar: View {
    let value: Double?
    var tint: Color = .accentColor
    var height: CGFloat = 5

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.12))
                if let v = value {
                    Capsule().fill(tint)
                        .frame(width: max(height, g.size.width * CGFloat(v)))
                        .animation(.easeOut(duration: 0.25), value: v)
                } else {
                    TimelineView(.animation) { tl in
                        let w = g.size.width * 0.3
                        let p = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.4) / 1.4
                        let x = (g.size.width + w) * (0.5 - 0.5 * cos(p * 2 * .pi)) - w   // qua lại mượt
                        Capsule().fill(tint).frame(width: w).offset(x: x)
                    }
                    .clipShape(Capsule())
                }
            }
        }
        .frame(height: height)
    }
}

// MARK: - Làm lần lượt nhiều file

extension TaskProgress {
    /// Xử lý từng file trên luồng nền, hiện "2/5 · tên file". Bấm × thì dừng sau file đang làm.
    static func batch(_ title: String, files: [URL], symbol: String, log: String,
                      doneTitle: @escaping (Int) -> String, work: @escaping (URL) throws -> Void) {
        guard !files.isEmpty else { return }
        let t = TaskProgress.start(title, detail: files.count > 1 ? "1/\(files.count) · \(files[0].lastPathComponent)" : files[0].lastPathComponent,
                                   value: files.count > 1 ? 0 : nil, file: files.count == 1 ? files[0] : nil,
                                   symbol: symbol, onCancel: {})
        DispatchQueue.global(qos: .userInitiated).async {
            var ok = 0
            var errors: [String] = []
            for (i, f) in files.enumerated() {
                if t.isCancelled { break }
                if files.count > 1 { t.update(Double(i) / Double(files.count), detail: "\(i + 1)/\(files.count) · \(f.lastPathComponent)") }
                do { try work(f); ok += 1 } catch { errors.append("\(f.lastPathComponent): \(error.localizedDescription)") }
            }
            appLog("\(log): ok=\(ok) lỗi=\(errors) hủy=\(t.isCancelled)")
            if t.isCancelled { return }
            if errors.isEmpty {
                t.update(1, detail: files.count == 1 ? files[0].lastPathComponent : "\(ok) file")
                t.finish(doneTitle(ok))
            } else {
                t.update(nil, detail: errors[0])
                t.fail(ok > 0 ? "Xong \(ok)/\(files.count) file" : "Không làm được")
            }
        }
    }
}
