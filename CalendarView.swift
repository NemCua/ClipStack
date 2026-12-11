// Lịch tháng gọn trong bảng tiện ích (⇧⌘H), có âm lịch Việt Nam (múi giờ +7).

import SwiftUI
import AppKit

// MARK: - Âm lịch (thuật toán Hồ Ngọc Đức, múi giờ +7)

enum Lunar {
    struct Date { let day: Int, month: Int, year: Int, leap: Bool }

    static func jd(_ d: Int, _ m: Int, _ y: Int) -> Int {
        let a = (14 - m) / 12, y2 = y + 4800 - a, m2 = m + 12 * a - 3
        var j = d + (153 * m2 + 2) / 5 + 365 * y2 + y2 / 4 - y2 / 100 + y2 / 400 - 32045
        if j < 2299161 { j = d + (153 * m2 + 2) / 5 + 365 * y2 + y2 / 4 - 32083 }
        return j
    }

    private static func newMoon(_ k: Int) -> Double {
        let kk = Double(k), T = kk / 1236.85, T2 = T * T, T3 = T2 * T, dr = Double.pi / 180
        var jd1 = 2415020.75933 + 29.53058868 * kk + 0.0001178 * T2 - 0.000000155 * T3
        jd1 += 0.00033 * sin((166.56 + 132.87 * T - 0.009173 * T2) * dr)
        let M = 359.2242 + 29.10535608 * kk - 0.0000333 * T2 - 0.00000347 * T3
        let Mpr = 306.0253 + 385.81691806 * kk + 0.0107306 * T2 + 0.00001236 * T3
        let F = 21.2964 + 390.67050646 * kk - 0.0016528 * T2 - 0.00000239 * T3
        var c1 = (0.1734 - 0.000393 * T) * sin(M * dr) + 0.0021 * sin(2 * dr * M)
        c1 -= 0.4068 * sin(Mpr * dr); c1 += 0.0161 * sin(dr * 2 * Mpr); c1 -= 0.0004 * sin(dr * 3 * Mpr)
        c1 += 0.0104 * sin(dr * 2 * F); c1 -= 0.0051 * sin(dr * (M + Mpr)); c1 -= 0.0074 * sin(dr * (M - Mpr))
        c1 += 0.0004 * sin(dr * (2 * F + M)); c1 -= 0.0004 * sin(dr * (2 * F - M)); c1 -= 0.0006 * sin(dr * (2 * F + Mpr))
        c1 += 0.0010 * sin(dr * (2 * F - Mpr)); c1 += 0.0005 * sin(dr * (2 * Mpr + M))
        let dt = T < -11
            ? 0.001 + 0.000839 * T + 0.0002261 * T2 - 0.00000845 * T3 - 0.000000081 * T * T3
            : -0.000278 + 0.000265 * T + 0.000262 * T2
        return jd1 + c1 - dt
    }

    private static let tz = 7.0
    private static func newMoonDay(_ k: Int) -> Int { Int(floor(newMoon(k) + 0.5 + tz / 24)) }

    private static func sunLongDay(_ dayNumber: Int) -> Int {
        let jdn = Double(dayNumber) - 0.5 - tz / 24
        let T = (jdn - 2451545.0) / 36525, T2 = T * T, dr = Double.pi / 180
        let M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2
        let L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2
        var DL = (1.914600 - 0.004817 * T - 0.000014 * T2) * sin(dr * M)
        DL += (0.019993 - 0.000101 * T) * sin(dr * 2 * M) + 0.000290 * sin(dr * 3 * M)
        var L = (L0 + DL) * dr
        L -= Double.pi * 2 * floor(L / (Double.pi * 2))
        return Int(floor(L / Double.pi * 6))
    }

    private static func month11(_ yy: Int) -> Int {
        let k = Int(floor(Double(jd(31, 12, yy) - 2415021) / 29.530588853))
        let nm = newMoonDay(k)
        return sunLongDay(nm) >= 9 ? newMoonDay(k - 1) : nm
    }

    private static func leapOffset(_ a11: Int) -> Int {
        let k = Int(floor((Double(a11) - 2415021.076998695) / 29.530588853 + 0.5))
        var last = 0, i = 1, arc = sunLongDay(newMoonDay(k + 1))
        repeat { last = arc; i += 1; arc = sunLongDay(newMoonDay(k + i)) } while arc != last && i < 14
        return i - 1
    }

    static func from(_ dd: Int, _ mm: Int, _ yy: Int) -> Date {
        let dayNumber = jd(dd, mm, yy)
        let k = Int(floor((Double(dayNumber) - 2415021.076998695) / 29.530588853))
        var monthStart = newMoonDay(k + 1)
        if monthStart > dayNumber { monthStart = newMoonDay(k) }
        var a11 = month11(yy), b11 = a11, year: Int
        if a11 >= monthStart { year = yy; a11 = month11(yy - 1) } else { year = yy + 1; b11 = month11(yy + 1) }
        let day = dayNumber - monthStart + 1
        let diff = Int(floor(Double(monthStart - a11) / 29))
        var leap = false, month = diff + 11
        if b11 - a11 > 365 {
            let lm = leapOffset(a11)
            if diff >= lm { month = diff + 10; if diff == lm { leap = true } }
        }
        if month > 12 { month -= 12 }
        if month >= 11 && diff < 4 { year -= 1 }
        return Date(day: day, month: month, year: year, leap: leap)
    }

    static let can = ["Giáp", "Ất", "Bính", "Đinh", "Mậu", "Kỷ", "Canh", "Tân", "Nhâm", "Quý"]
    static let chi = ["Tý", "Sửu", "Dần", "Mão", "Thìn", "Tỵ", "Ngọ", "Mùi", "Thân", "Dậu", "Tuất", "Hợi"]
    static func yearName(_ y: Int) -> String { can[(y + 6) % 10] + " " + chi[(y + 8) % 12] }
    static func dayName(_ d: Int, _ m: Int, _ y: Int) -> String {
        let j = jd(d, m, y); return can[(j + 9) % 10] + " " + chi[(j + 1) % 12]
    }
}

// MARK: - Bắt cuộn chuột / vuốt hai ngón (chỉ nhận sự kiện cuộn, nhấp vẫn xuyên qua)

struct ScrollCatcher: NSViewRepresentable {
    var onStep: (Int) -> Void   // +1 khi cuộn lên, -1 khi cuộn xuống

    func makeNSView(context: Context) -> V { let v = V(); v.onStep = onStep; return v }
    func updateNSView(_ v: V, context: Context) { v.onStep = onStep }

    final class V: NSView {
        var onStep: ((Int) -> Void)?
        private var acc: CGFloat = 0
        override func hitTest(_ p: NSPoint) -> NSView? {
            NSApp.currentEvent?.type == .scrollWheel ? super.hitTest(p) : nil
        }
        override func scrollWheel(with e: NSEvent) {
            if e.phase == .began { acc = 0 }
            acc += e.scrollingDeltaY
            let step: CGFloat = e.hasPreciseScrollingDeltas ? 14 : 0.9
            while abs(acc) >= step {
                onStep?(acc > 0 ? 1 : -1)
                acc -= acc > 0 ? step : -step
            }
        }
    }
}

// MARK: - Giao diện lịch

struct CalendarSection: View {
    @State private var shown = Foundation.Date()     // tháng đang xem
    @State private var selected = Foundation.Date()

    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; return c   // tuần bắt đầu thứ Hai
    }
    private let weekdays = ["T2", "T3", "T4", "T5", "T6", "T7", "CN"]

    var body: some View {
        let today = Foundation.Date()
        let ms = cal.dateComponents([.year, .month], from: shown)
        let first = cal.date(from: ms) ?? today
        let lead = (cal.component(.weekday, from: first) + 5) % 7   // số ô trống trước ngày 1 (T2 = 0)
        let start = cal.date(byAdding: .day, value: -lead, to: first) ?? first
        let days = (0..<42).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let firstLunar = Lunar.from(1, ms.month ?? 1, ms.year ?? 2000)

        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Tháng \(ms.month ?? 0), \(String(ms.year ?? 0))")
                        .font(.system(size: 15, weight: .semibold)).lineLimit(1).fixedSize()
                    Text("Năm \(Lunar.yearName(firstLunar.year))")
                        .font(.system(size: 10)).foregroundStyle(.secondary).lineLimit(1).fixedSize()
                }
                Spacer()
                navButton("chevron.left") { move(-1) }
                Button("Hôm nay") { shown = today; selected = today }
                    .buttonStyle(.plain).font(.system(size: 11, weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 6).padding(.vertical, 3)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                navButton("chevron.right") { move(1) }
            }

            HStack(spacing: 0) {
                ForEach(Array(weekdays.enumerated()), id: \.offset) { i, w in
                    Text(w).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(i == 6 ? Color.red.opacity(0.8) : .secondary)
                        .frame(maxWidth: .infinity)
                }
            }

            VStack(spacing: 2) {
                ForEach(0..<6, id: \.self) { row in
                    HStack(spacing: 2) {
                        ForEach(0..<7, id: \.self) { col in
                            cell(days[row * 7 + col], col: col, month: ms.month ?? 0, today: today)
                        }
                    }
                }
            }
            .overlay(ScrollCatcher { move(-$0) })

            Divider().opacity(0.5)
            detail
        }
    }

    private func cell(_ d: Foundation.Date, col: Int, month: Int, today: Foundation.Date) -> some View {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        let l = Lunar.from(c.day!, c.month!, c.year!)
        let inMonth = c.month == month
        let isToday = cal.isDate(d, inSameDayAs: today)
        let isSel = cal.isDate(d, inSameDayAs: selected)
        let lunarText = l.day == 1 ? "\(l.day)/\(l.month)" : "\(l.day)"
        return Button { selected = d } label: {
            VStack(spacing: 0) {
                Text("\(c.day!)")
                    .font(.system(size: 13, weight: isToday ? .bold : .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(isToday ? Color.white : (col == 6 ? Color.red.opacity(0.85) : Color.primary))
                Text(lunarText)
                    .font(.system(size: 8.5, weight: l.day == 1 || l.day == 15 ? .semibold : .regular)).monospacedDigit()
                    .foregroundStyle(isToday ? Color.white.opacity(0.85)
                                     : (l.day == 1 || l.day == 15 ? Color.orange : Color.secondary))
            }
            .frame(maxWidth: .infinity).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 7).fill(isToday ? Color.accentColor : Color.clear))
            .overlay(RoundedRectangle(cornerRadius: 7)
                .strokeBorder(isSel && !isToday ? Color.accentColor.opacity(0.8) : .clear, lineWidth: 1.5))
            .opacity(inMonth ? 1 : 0.35)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var detail: some View {
        let c = cal.dateComponents([.year, .month, .day, .weekday], from: selected)
        let l = Lunar.from(c.day!, c.month!, c.year!)
        let wd = ["Chủ Nhật", "Thứ Hai", "Thứ Ba", "Thứ Tư", "Thứ Năm", "Thứ Sáu", "Thứ Bảy"][(c.weekday! - 1) % 7]
        let start = cal.startOfDay(for: Foundation.Date())
        let delta = cal.dateComponents([.day], from: start, to: cal.startOfDay(for: selected)).day ?? 0
        let rel = delta == 0 ? "hôm nay" : (delta > 0 ? "\(delta) ngày nữa" : "\(-delta) ngày trước")
        return VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text("\(wd), \(c.day!)/\(c.month!)/\(String(c.year!))").font(.system(size: 12, weight: .semibold))
                Spacer()
                Text(rel).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            Text("Âm lịch: \(l.day)/\(l.month)\(l.leap ? " nhuận" : "") năm \(Lunar.yearName(l.year)) · ngày \(Lunar.dayName(c.day!, c.month!, c.year!))")
                .font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    private func navButton(_ icon: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 11, weight: .semibold))
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.primary.opacity(0.08)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
    }

    private func move(_ n: Int) {
        if let d = cal.date(byAdding: .month, value: n, to: shown) { shown = d }
    }
}
