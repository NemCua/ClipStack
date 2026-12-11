// Hẹn giờ + bấm giờ trong bảng tiện ích (⇧⌘H).
// Hẹn giờ vẫn chạy khi bảng đóng (giờ còn lại hiện trên thanh menu), hết giờ thì chuông kêu tới khi bấm tắt.
// Tắt app rồi mở lại vẫn nhớ hẹn giờ đang chạy.

import AppKit
import SwiftUI

final class TimerModel: ObservableObject {
    enum Kind { case countdown, stopwatch }

    // Hẹn giờ
    private(set) var duration: TimeInterval = 5 * 60     // thời lượng đặt
    private(set) var endDate: Date?                      // đang chạy
    private(set) var pausedLeft: TimeInterval?           // đang tạm dừng
    private(set) var clock = false                       // true = báo thức theo giờ (vd 9:00), không phải đếm ngược
    // Bấm giờ
    private(set) var swStart: Date?
    private(set) var swAccum: TimeInterval = 0
    private(set) var laps: [TimeInterval] = []

    /// Bảng đang hiện thì mới vẽ lại mỗi giây (ẩn thì không tốn gì)
    var visible = false { didSet { if visible { objectWillChange.send() } } }
    var onTick: ((String?) -> Void)?       // chữ hiện trên thanh menu (nil = không có gì đang chạy)
    var onFinish: (() -> Void)?
    private var timer: Timer?

    init() {
        let d = UserDefaults.standard
        if d.object(forKey: "timerDuration") != nil { duration = d.double(forKey: "timerDuration") }
        if let e = d.object(forKey: "timerEnd") as? Date {
            if e > Date() { endDate = e } else { d.removeObject(forKey: "timerEnd") }
        }
        if d.object(forKey: "timerPausedLeft") != nil { pausedLeft = d.double(forKey: "timerPausedLeft") }
        clock = endDate != nil && d.bool(forKey: "timerClock")
        DispatchQueue.main.async { self.syncTicker() }
    }

    // MARK: trạng thái

    var running: Bool { endDate != nil }
    var paused: Bool { pausedLeft != nil }
    var left: TimeInterval {
        if let e = endDate { return max(0, e.timeIntervalSinceNow) }
        return pausedLeft ?? duration
    }
    var progress: Double { duration > 0 ? 1 - left / duration : 0 }
    var swRunning: Bool { swStart != nil }
    var swElapsed: TimeInterval { swAccum + (swStart.map { Date().timeIntervalSince($0) } ?? 0) }

    // MARK: hẹn giờ

    func set(minutes: Double) {
        guard !running else { return }
        duration = max(1, minutes * 60)
        pausedLeft = nil
        save(); changed()
    }

    func adjust(seconds: Double) {
        if let e = endDate {
            endDate = max(Date().addingTimeInterval(1), e.addingTimeInterval(seconds))
            duration = max(duration + seconds, left)
        } else if let p = pausedLeft {
            pausedLeft = max(1, p + seconds)
            duration = max(duration + seconds, pausedLeft!)
        } else {
            duration = min(max(1, duration + seconds), 24 * 3600)
        }
        save(); changed()
    }

    /// Báo thức lúc giờ:phút (đã qua thì là ngày mai). Thay cho hẹn giờ đang chạy nếu có
    func startAt(hour: Int, minute: Int) {
        let cal = Calendar.current
        let now = Date()
        var target = cal.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        if target <= now.addingTimeInterval(1) { target = cal.date(byAdding: .day, value: 1, to: target) ?? target }
        endDate = target
        duration = target.timeIntervalSince(now)
        pausedLeft = nil
        clock = true
        save(); changed()
    }

    func start() {
        guard !running else { return }
        clock = false
        endDate = Date().addingTimeInterval(pausedLeft ?? duration)
        pausedLeft = nil
        save(); changed()
    }

    func pause() {
        guard let e = endDate else { return }
        clock = false
        pausedLeft = max(1, e.timeIntervalSinceNow)
        endDate = nil
        save(); changed()
    }

    func reset() {
        endDate = nil
        pausedLeft = nil
        clock = false
        save(); changed()
    }

    /// Hết giờ rồi bấm "thêm 5 phút"
    func snooze(minutes: Double) {
        clock = false
        duration = minutes * 60
        endDate = Date().addingTimeInterval(duration)
        pausedLeft = nil
        save(); changed()
    }

    // MARK: bấm giờ

    func swToggle() {
        if let s = swStart { swAccum += Date().timeIntervalSince(s); swStart = nil }
        else { swStart = Date() }
        changed()
    }
    func swLap() { if swRunning { laps.insert(swElapsed, at: 0); changed() } }
    func swReset() { swStart = nil; swAccum = 0; laps = []; changed() }

    // MARK: nội bộ

    private func save() {
        let d = UserDefaults.standard
        d.set(duration, forKey: "timerDuration")
        if let e = endDate { d.set(e, forKey: "timerEnd") } else { d.removeObject(forKey: "timerEnd") }
        if let p = pausedLeft { d.set(p, forKey: "timerPausedLeft") } else { d.removeObject(forKey: "timerPausedLeft") }
        d.set(clock, forKey: "timerClock")
    }

    private func changed() {
        objectWillChange.send()
        syncTicker()
        tick()
    }

    /// Chỉ chạy đồng hồ nội bộ khi có thứ gì đang đếm
    private func syncTicker() {
        let need = running || swRunning
        if need, timer == nil {
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if !need {
            timer?.invalidate(); timer = nil
            onTick?(paused ? "⏸ " + Self.fmt(left) : nil)
        }
    }

    private var lastShown = ""
    /// Giờ báo thức vừa reo (để ghi lên bảng báo), nil nếu là đếm ngược
    private(set) var finishedClock: Date?
    private func tick() {
        if let e = endDate, e <= Date() {
            endDate = nil
            finishedClock = clock ? e : nil
            clock = false
            save()
            syncTicker()
            objectWillChange.send()
            onFinish?()
            return
        }
        let s = running ? Self.fmt(left) : (swRunning ? "⏱ " + Self.fmt(swElapsed) : (paused ? "⏸ " + Self.fmt(left) : ""))
        if s != lastShown {
            lastShown = s
            onTick?(s.isEmpty ? nil : s)
            if visible { objectWillChange.send() }
        }
    }

    static func fmt(_ t: TimeInterval, tenths: Bool = false) -> String {
        let total = Int(t.rounded(.up))
        let h = total / 3600, m = (total % 3600) / 60, s = total % 60
        if tenths {
            let tt = Int(t * 10) % 10
            let whole = Int(t)
            let hh = whole / 3600, mm = (whole % 3600) / 60, ss = whole % 60
            return hh > 0 ? String(format: "%d:%02d:%02d.%d", hh, mm, ss, tt) : String(format: "%02d:%02d.%d", mm, ss, tt)
        }
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%02d:%02d", m, s)
    }
}

// MARK: - Giao diện trong bảng

struct TimerSection: View {
    @ObservedObject var t: TimerModel
    enum Page { case countdown, clock, stopwatch }
    @State private var page: Page = .countdown
    @State private var aHour = (Calendar.current.component(.hour, from: Date()) + 1) % 24
    @State private var aMinute = 0
    @ObservedObject var alarm: TimerAlarm

    private let presets: [Double] = [1, 3, 5, 10, 15, 25, 30, 45, 60]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Picker("", selection: $page) {
                Text("Hẹn giờ").tag(Page.countdown)
                Text("Báo thức").tag(Page.clock)
                Text("Bấm giờ").tag(Page.stopwatch)
            }
            .pickerStyle(.segmented).labelsHidden().controlSize(.small)
            if alarm.ringing {
                Button { alarm.dismiss() } label: {
                    Label("Tắt chuông", systemImage: "bell.slash.fill").font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity).padding(.vertical, 8)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.35)))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            switch page {
            case .countdown: countdownView
            case .clock: clockView
            case .stopwatch: stopwatchView
            }
            Spacer(minLength: 0)
        }
        .frame(height: 330, alignment: .top)   // cao cố định để bảng không nhảy kích thước
    }

    private var countdownView: some View {
        VStack(spacing: 10) {
            ZStack {
                Circle().stroke(Color.primary.opacity(0.1), lineWidth: 6)
                Circle().trim(from: 0, to: t.running || t.paused ? 1 - t.progress : 1)
                    .stroke(t.paused ? Color.yellow : Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                VStack(spacing: 2) {
                    Text(TimerModel.fmt(t.left))
                        .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
                    if t.running, let e = t.endDate {
                        Text("xong lúc \(e.formatted(date: .omitted, time: .shortened))")
                            .font(.system(size: 10)).foregroundStyle(.secondary)
                    } else if t.paused {
                        Text("đang tạm dừng").font(.system(size: 10)).foregroundStyle(.orange)
                    }
                }
            }
            .frame(width: 140, height: 140)
            .frame(maxWidth: .infinity)

            HStack(spacing: 6) {
                pill("−1p") { t.adjust(seconds: -60) }
                pill("+1p") { t.adjust(seconds: 60) }
                pill("+5p") { t.adjust(seconds: 300) }
                pill("+10p") { t.adjust(seconds: 600) }
            }
            if !t.running && !t.paused {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 5), spacing: 6) {
                    ForEach(presets, id: \.self) { m in
                        pill(m >= 60 ? "1 giờ" : "\(Int(m))p", selected: abs(t.duration - m * 60) < 1) { t.set(minutes: m) }
                    }
                }
            }
            HStack(spacing: 8) {
                if t.running {
                    bigButton("Tạm dừng", "pause.fill", .orange) { t.pause() }
                } else {
                    bigButton(t.paused ? "Tiếp tục" : "Bắt đầu", "play.fill", .accentColor) { t.start() }
                }
                if t.running || t.paused {
                    bigButton("Đặt lại", "arrow.counterclockwise", .secondary) { t.reset() }
                }
            }
        }
    }

    static func nextHour() -> Date {
        let cal = Calendar.current
        let h = cal.component(.hour, from: Date())
        return cal.date(bySettingHour: (h + 1) % 24, minute: 0, second: 0, of: Date()) ?? Date()
    }

    private var clockView: some View {
        VStack(spacing: 12) {
            if t.running && t.clock, let e = t.endDate {
                VStack(spacing: 4) {
                    Image(systemName: "alarm.fill").font(.system(size: 22)).foregroundStyle(.orange)
                    Text(e.formatted(date: .omitted, time: .shortened))
                        .font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
                    Text((Calendar.current.isDateInToday(e) ? "hôm nay" : "ngày mai") + " · còn " + TimerModel.fmt(t.left))
                        .font(.system(size: 11)).foregroundStyle(.secondary).monospacedDigit()
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                bigButton("Hủy báo thức", "xmark", .secondary) { t.reset() }
            } else {
                HStack(spacing: 6) {
                    wheel(value: $aHour, count: 24)
                    Text(":").font(.system(size: 34, weight: .semibold, design: .rounded)).foregroundStyle(.secondary)
                        .padding(.bottom, 4)
                    wheel(value: $aMinute, count: 60)
                }
                .frame(maxWidth: .infinity)
                HStack(spacing: 6) {
                    ForEach([0, 15, 30, 45], id: \.self) { m in
                        pill(String(format: ":%02d", m), selected: aMinute == m) { aMinute = m }
                    }
                }
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 4), spacing: 6) {
                    ForEach(["6:00", "7:00", "8:00", "9:00", "12:00", "13:30", "17:00", "22:00"], id: \.self) { s in
                        let hm = s.split(separator: ":").compactMap { Int($0) }
                        pill(s, selected: aHour == hm[0] && aMinute == hm[1]) { aHour = hm[0]; aMinute = hm[1] }
                    }
                }
                Text(t.running ? "Đặt báo thức sẽ thay cho hẹn giờ đang chạy" : untilText)
                    .font(.system(size: 10)).foregroundStyle(.secondary).monospacedDigit()
                bigButton("Đặt báo thức \(String(format: "%02d:%02d", aHour, aMinute))", "alarm.fill", .accentColor) {
                    t.startAt(hour: aHour, minute: aMinute)
                }
            }
        }
    }

    /// "Báo sau 2 giờ 15 phút (ngày mai)"
    private var untilText: String {
        let cal = Calendar.current, now = Date()
        var target = cal.date(bySettingHour: aHour, minute: aMinute, second: 0, of: now) ?? now
        if target <= now { target = cal.date(byAdding: .day, value: 1, to: target) ?? target }
        let mins = Int(ceil(target.timeIntervalSince(now) / 60))
        let h = mins / 60, m = mins % 60
        let span = h > 0 ? (m > 0 ? "\(h) giờ \(m) phút" : "\(h) giờ") : "\(m) phút"
        return "Báo sau \(span)" + (cal.isDateInToday(target) ? "" : " (ngày mai)")
    }

    /// Ô số có nút ▲▼; cuộn chuột / vuốt hai ngón trên số cũng đổi được
    private func wheel(value: Binding<Int>, count: Int) -> some View {
        let step = { (d: Int) in value.wrappedValue = (value.wrappedValue + d + count) % count }
        return VStack(spacing: 0) {
            Button { step(1) } label: {
                Image(systemName: "chevron.up").font(.system(size: 11, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 20).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(.secondary)
            Text(String(format: "%02d", value.wrappedValue))
                .font(.system(size: 40, weight: .semibold, design: .rounded)).monospacedDigit()
                .frame(maxWidth: .infinity)
                .overlay(ScrollCatcher { step($0) })
            Button { step(-1) } label: {
                Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold))
                    .frame(maxWidth: .infinity).frame(height: 20).contentShape(Rectangle())
            }.buttonStyle(.plain).foregroundStyle(.secondary)
        }
        .frame(width: 84)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.primary.opacity(0.06)))
    }

    private var stopwatchView: some View {
        VStack(spacing: 10) {
            TimelineView(.animation(minimumInterval: 0.1, paused: !t.swRunning)) { _ in
                Text(TimerModel.fmt(t.swElapsed, tenths: true))
                    .font(.system(size: 30, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            HStack(spacing: 8) {
                bigButton(t.swRunning ? "Dừng" : (t.swElapsed > 0 ? "Tiếp tục" : "Bắt đầu"),
                          t.swRunning ? "pause.fill" : "play.fill", t.swRunning ? .orange : .accentColor) { t.swToggle() }
                if t.swRunning {
                    bigButton("Vòng", "flag.fill", .secondary) { t.swLap() }
                } else if t.swElapsed > 0 {
                    bigButton("Đặt lại", "arrow.counterclockwise", .secondary) { t.swReset() }
                }
            }
            if !t.laps.isEmpty {
                ScrollView {
                    VStack(spacing: 3) {
                        ForEach(Array(t.laps.enumerated()), id: \.offset) { i, lap in
                            let prev = i + 1 < t.laps.count ? t.laps[i + 1] : 0
                            HStack {
                                Text("Vòng \(t.laps.count - i)").font(.system(size: 11)).foregroundStyle(.secondary)
                                Spacer()
                                Text("+" + TimerModel.fmt(lap - prev, tenths: true)).font(.system(size: 11)).foregroundStyle(.secondary)
                                Text(TimerModel.fmt(lap, tenths: true)).font(.system(size: 11, weight: .medium))
                                    .frame(minWidth: 64, alignment: .trailing)
                            }
                            .monospacedDigit()
                        }
                    }
                }
                .frame(maxHeight: 110)
            }
        }
    }

    private func pill(_ s: String, selected: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(s).font(.system(size: 11, weight: .medium)).monospacedDigit()
                .frame(maxWidth: .infinity).padding(.vertical, 4)
                .background(RoundedRectangle(cornerRadius: 6).fill(selected ? Color.accentColor.opacity(0.35) : Color.primary.opacity(0.08)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func bigButton(_ s: String, _ icon: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(s, systemImage: icon).font(.system(size: 12, weight: .semibold))
                .frame(maxWidth: .infinity).padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(color.opacity(0.22)))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Báo hết giờ

/// Bảng báo nhận được phím (↩ / Esc / phím cách để tắt) mà không kéo app khác ra khỏi tiêu điểm lâu
private final class AlarmPanel: NSPanel {
    var onKey: ((NSEvent) -> Bool)?
    override var canBecomeKey: Bool { true }
    override func keyDown(with e: NSEvent) { if onKey?(e) != true { super.keyDown(with: e) } }
}

/// Lớp chứa SwiftUI nhận cả cú nhấp đầu tiên (không cần nhấp 1 lần để "chọn cửa sổ" trước)
private final class FirstClickHost<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

final class TimerAlarm: ObservableObject {
    private var panel: AlarmPanel?
    private var sound: NSSound?
    private var stopTimer: Timer?
    private var keyMonitor: Any?
    @Published private(set) var ringing = false
    var onSnooze: ((Double) -> Void)?

    func ring(title: String, label: String) {
        dismiss()
        ringing = true
        let view = VStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "alarm.fill").font(.system(size: 20)).foregroundStyle(.orange)
                Text(title).font(.system(size: 18, weight: .bold))
            }
            Text(label).font(.system(size: 12)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Thêm 1 phút") { [weak self] in self?.onSnooze?(1); self?.dismiss() }
                Button("Thêm 5 phút") { [weak self] in self?.onSnooze?(5); self?.dismiss() }
                Button { [weak self] in self?.dismiss() } label: {
                    Text("Tắt chuông").fontWeight(.semibold).frame(minWidth: 90)
                }
                .keyboardShortcut(.defaultAction)
            }
            .controlSize(.large)
            Text("↩ / Esc / phím cách để tắt · \(Shortcuts.label("timer")) cũng tắt").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
        .padding(18)
        .frame(width: 380)
        .background(VisualEffect())
        .clipShape(RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Color.orange.opacity(0.7), lineWidth: 2))

        let host = FirstClickHost(rootView: view)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)
        let p = AlarmPanel(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .popUpMenu
        p.isReleasedWhenClosed = false
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        p.contentView = host
        p.onKey = { [weak self] e in
            if [36, 76, 53, 49].contains(Int(e.keyCode)) { self?.dismiss(); return true }   // ↩, enter, Esc, cách
            return false
        }
        let scr = NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) } ?? NSScreen.main
        if let vf = scr?.visibleFrame {
            p.setFrameOrigin(NSPoint(x: vf.midX - size.width / 2, y: vf.maxY - size.height - 60))
        }
        p.orderFrontRegardless()
        p.makeKey()
        panel = p
        // Esc khi đang ở app khác (bảng không giữ được phím) cũng tắt
        keyMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { [weak self] e in
            if e.keyCode == 53 { DispatchQueue.main.async { self?.dismiss() } }
        }

        // chuông to, lặp lại; tự im sau 3 phút
        let s = NSSound(data: Self.beepData)
        s?.volume = 1
        s?.loops = true
        s?.play()
        sound = s
        stopTimer = Timer.scheduledTimer(withTimeInterval: 180, repeats: false) { [weak self] _ in self?.stopSound() }
        appLog("hẹn giờ: hết giờ")
    }

    private func stopSound() {
        stopTimer?.invalidate(); stopTimer = nil
        sound?.stop(); sound = nil
    }

    func dismiss() {
        stopSound()
        if let m = keyMonitor { NSEvent.removeMonitor(m); keyMonitor = nil }
        panel?.orderOut(nil)
        panel = nil
        if ringing { ringing = false }
    }

    /// Tiếng "bíp bíp bíp bíp" kiểu đồng hồ báo thức, tạo sẵn thành WAV (to hơn hẳn âm "Glass" của máy)
    static let beepData: Data = {
        let rate = 44100
        var samples = [Int16]()
        func tone(_ dur: Double, _ f: Double) {
            let n = Int(dur * Double(rate))
            for i in 0..<n {
                let t = Double(i) / Double(rate)
                let env = min(1, Double(i) / 300, Double(n - i) / 300)        // vuốt đầu/cuối cho khỏi tiếng "tạch"
                var v = sin(2 * .pi * f * t) + 0.35 * sin(2 * .pi * f * 2 * t) + 0.2 * sin(2 * .pi * f * 3 * t)
                v = max(-1, min(1, v * 0.9))
                samples.append(Int16(v * env * 32000))
            }
        }
        func silence(_ dur: Double) { samples += Array(repeating: 0, count: Int(dur * Double(rate))) }
        for _ in 0..<4 { tone(0.11, 1760); silence(0.07) }
        silence(0.55)
        var d = Data()
        func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        d.append(contentsOf: Array("RIFF".utf8)); u32(36 + bytes); d.append(contentsOf: Array("WAVE".utf8))
        d.append(contentsOf: Array("fmt ".utf8)); u32(16); u16(1); u16(1); u32(UInt32(rate)); u32(UInt32(rate * 2)); u16(2); u16(16)
        d.append(contentsOf: Array("data".utf8)); u32(bytes)
        samples.withUnsafeBytes { d.append(contentsOf: $0) }
        return d
    }()
}
