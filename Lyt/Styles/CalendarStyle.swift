import LytCore
import SwiftUI

/// The calendar style: the song as a stretch of a calendar, one second of song to one hour, so a line is an event a
/// few hours long and the song fills about nine days from the first Monday of this month. The window moves between
/// the Year, Month, Week and Day views as the song goes, and opens the event being sung: in place in the day view, as
/// a popover or in an inspector at the side in the others. The route changes from section to section, so it doesn't
/// play the same way twice: each section has a home view, one line looks at it from another, and a section may step
/// in through the views on its way. Gaps zoom out to the month, and the song opens and closes on the year.
struct CalendarStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    enum Zoom: Int, CaseIterable {
        case day, week, month, year
        var label: String { ["Day", "Week", "Month", "Year"][rawValue] }
    }
    enum Open { case inline, popover, inspector }

    @State private var zoom: Zoom = .year
    @State private var open: Open = .inline
    /// The last change zoomed out, so views swap the other way.
    @State private var outward = false
    @Namespace private var ns

    private var size: CGFloat { base * 0.4 }
    /// Day view: points per hour (one second of song).
    private var pph: CGFloat { size * 1.2 }
    private var accent: Color { Color(rgb: colors.highlight) }
    private var dim: Color { Color(rgb: colors.secondary) }
    private var ink: Color { Color(rgb: colors.text) }
    private let red = Color(red: 1, green: 0.27, blue: 0.23)

    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    // MARK: - calendar time

    private static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.firstWeekday = 2
        return c
    }()

    /// Song second 0 is midnight on the first Monday of this month.
    private static let origin: Date = {
        let c = cal
        var d = c.date(from: c.dateComponents([.year, .month], from: Date()))!
        while c.component(.weekday, from: d) != 2 { d = c.date(byAdding: .day, value: 1, to: d)! }
        return d
    }()

    private func date(_ t: Double) -> Date { Self.origin.addingTimeInterval(t * 3600) }
    /// Days since the first Monday.
    private func day(_ t: Double) -> Int { Int(floor(t / 24)) }
    private static func key(_ d: Date) -> Int {
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return c.year! * 10000 + c.month! * 100 + c.day!
    }

    private func end(_ i: Int) -> Double { i + 1 < lines.count ? lines[i + 1].t : lines[i].t + 4 }
    private var sungLines: [Int] { lines.indices.filter { !lines[$0].text.isEmpty } }
    private var isSinging: Bool { lines.indices.contains(index) && !lines[index].text.isEmpty }

    private func time(_ t: Double) -> String { date(t).formatted(.dateTime.hour().minute()) }
    private func when(_ i: Int) -> String {
        date(lines[i].t).formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)) + " · " + time(lines[i].t) + " – " + time(end(i))
    }
    private static func hour(_ h: Int) -> String {
        let h = h % 24
        return "\(h % 12 == 0 ? 12 : h % 12) \(h < 12 ? "AM" : "PM")"
    }

    // MARK: - the route

    /// A choice fixed by `seed` and `salt`: in 0..<n.
    private func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    /// Where the line being sung is shown, and how its event opens.
    private var shot: (Zoom, Open) {
        guard isSinging else {
            let gaps = (0..<max(0, index)).filter { lines[$0].text.isEmpty }.count
            return (roll(gaps, 1, 3) == 0 ? .year : .month, .inline)
        }
        let sec = plan.section[index]
        let k = (0..<index).filter { !lines[$0].text.isEmpty && plan.section[$0] == sec }.count
        let home: Zoom = [.day, .week, .day, .month][roll(sec, 2, 4)]
        let away: Zoom = home == .day ? (roll(sec, 3, 2) == 0 ? .week : .month) : .day
        var z = k == 1 + roll(sec, 4, 3) ? away : home
        if k == 0, z == .day, roll(sec, 5, 2) == 0 { z = .week }
        let o: Open = z == .day ? .inline : (roll(sec, 6, 2) == 0 ? .popover : .inspector)
        return (z, o)
    }

    private func go(_ z: Zoom, _ o: Open) {
        guard z != zoom || o != open else { return }
        outward = z.rawValue > zoom.rawValue
        withAnimation(.spring(duration: 0.7, bounce: 0)) { zoom = z; open = o }
    }

    private func wait(_ ms: Int) async -> Bool {
        try? await Task.sleep(for: .milliseconds(ms))
        return !Task.isCancelled
    }

    private func follow() async {
        let all = sungLines
        if let first = all.first, index < first {
            // the song opens on the year, then finds its month
            go(.year, .inline)
            guard await wait(1600) else { return }
            go(.month, .inline)
            return
        }
        if let last = all.last, index > last {
            go(.month, .inline)
            guard await wait(2200) else { return }
            go(.year, .inline)
            return
        }
        let (z, o) = shot
        if isSinging {
            let sec = plan.section[index]
            let opens = (0..<index).last(where: { !lines[$0].text.isEmpty }).map { plan.section[$0] != sec } ?? true
            // a section may step in through the views: month, then week, then where it's going
            if opens, z.rawValue < Zoom.month.rawValue, zoom.rawValue >= Zoom.month.rawValue, roll(sec, 7, 2) == 0 {
                if z == .day {
                    go(.week, .inline)
                    guard await wait(700) else { return }
                }
            }
        }
        go(z, o)
    }

    // MARK: - body

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.88, size * 42)
            let height = geo.size.height * 0.86
            let side = sidebar
            HStack(alignment: .top, spacing: size * 0.9) {
            if side == .left { agenda(height: height).transition(.move(edge: .leading).combined(with: .opacity)) }
            VStack(alignment: .leading, spacing: size * 0.7) {
                header
                GeometryReader { g in
                    ZStack(alignment: .topLeading) {
                        Group {
                            switch zoom {
                            case .year: yearView(g.size)
                            case .month: monthView(g.size)
                            case .week: weekView(g.size)
                            case .day: dayView(g.size)
                            }
                        }
                        .id(zoom)
                        .transition(.asymmetric(insertion: .scale(scale: outward ? 1.12 : 0.88).combined(with: .opacity),
                                                removal: .scale(scale: outward ? 0.9 : 1.1).combined(with: .opacity)))
                    }
                    .frame(width: g.size.width, height: g.size.height, alignment: .topLeading)
                }
                .clipped()
            }
            if side == .right { agenda(height: height).transition(.move(edge: .trailing).combined(with: .opacity)) }
            }
            .frame(width: width, height: height)
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(duration: 0.8, bounce: 0.05), value: side)
        }
        .task(id: index) { await follow() }
    }

    private var header: some View {
        let d = date(clock.0)
        let title: Text = switch zoom {
        case .year: Text(d.formatted(.dateTime.year()))
        case .month, .week: Text(d.formatted(.dateTime.month(.wide))) + Text(" " + d.formatted(.dateTime.year())).foregroundColor(dim)
        case .day: Text(d.formatted(.dateTime.weekday(.wide))) + Text(" " + d.formatted(.dateTime.day().month(.wide))).foregroundColor(dim)
        }
        return HStack(alignment: .firstTextBaseline, spacing: size * 0.4) {
            title
                .font(.system(size: size * 1.15, weight: .bold))
                .foregroundStyle(ink)
                .contentTransition(.opacity)
                .animation(.easeOut(duration: 0.3), value: zoom)
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                ForEach(Zoom.allCases, id: \.self) { z in
                    Text(z.label)
                        .font(.system(size: size * 0.42, weight: .medium))
                        .foregroundStyle(zoom == z ? ink : dim)
                        .padding(.horizontal, size * 0.55)
                        .padding(.vertical, size * 0.2)
                        .background {
                            if zoom == z { Capsule().fill(Color.white.opacity(0.16)).matchedGeometryEffect(id: "zoom", in: ns) }
                        }
                }
            }
            .padding(size * 0.1)
            .background(Capsule().fill(Color.white.opacity(0.06)))
        }
    }

    // MARK: - the sidebar

    /// This section's window: just the calendar, or with the sidebar (this month and the day's list) on one side.
    private enum Side: Int { case none, left, right }
    private var sidebar: Side { Side(rawValue: SectionLayout.pick(lines, index: index, salt: 44, of: 3))! }

    private func agenda(height: CGFloat) -> some View {
        let today = date(clock.0)
        let c = Self.cal.dateComponents([.year, .month], from: today)
        let w = size * 8
        let coming = sungLines.filter { $0 >= index }.prefix(5)
        return VStack(alignment: .leading, spacing: size * 0.5) {
            miniMonth(year: c.year!, month: c.month!, w: w, h: w * 0.95, today: today, busy: eventDays)
            Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)
            Text("Coming up")
                .font(.system(size: size * 0.42, weight: .semibold))
                .foregroundStyle(dim)
            ForEach(Array(coming), id: \.self) { i in
                HStack(alignment: .top, spacing: size * 0.25) {
                    RoundedRectangle(cornerRadius: 2).fill(i == index ? accent : dim.opacity(0.4)).frame(width: size * 0.12)
                    VStack(alignment: .leading, spacing: size * 0.06) {
                        Text(lines[i].text).lineLimit(2)
                            .font(.system(size: size * 0.42, weight: i == index ? .semibold : .regular))
                            .foregroundStyle(i == index ? ink : dim)
                        Text(time(lines[i].t))
                            .font(.system(size: size * 0.34).monospacedDigit())
                            .foregroundStyle(dim.opacity(0.7))
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(width: w, height: height, alignment: .topLeading)
        .padding(.horizontal, size * 0.5)
        .padding(.vertical, size * 0.6)
        .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color.white.opacity(0.04)))
        .animation(.easeOut(duration: 0.3), value: index)
    }

    // MARK: - the opened event

    private func card(width: CGFloat) -> some View {
        let next = ((index + 1)..<lines.count).first { !lines[$0].text.isEmpty }
        return VStack(alignment: .leading, spacing: size * 0.32) {
            HStack(spacing: size * 0.25) {
                Circle().fill(accent).frame(width: size * 0.3, height: size * 0.3)
                Text(plan.repeated[index] ? "Hook" : "Verse")
                    .font(.system(size: size * 0.4, weight: .semibold))
                    .foregroundStyle(dim)
            }
            title(index, now: true, scale: 0.95).lineLimit(3)
            Text(when(index))
                .font(.system(size: size * 0.42).monospacedDigit())
                .foregroundStyle(dim)
            if plan.repeated[index] {
                Label("Repeats", systemImage: "repeat")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(dim)
            }
            if let n = next {
                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1).padding(.vertical, size * 0.1)
                Text("Up next")
                    .font(.system(size: size * 0.36, weight: .semibold))
                    .foregroundStyle(dim.opacity(0.7))
                Text(lines[n].text)
                    .font(.system(size: size * 0.45))
                    .foregroundStyle(dim)
                    .lineLimit(2)
            }
        }
        .padding(size * 0.6)
        .frame(width: width, alignment: .leading)
        .pickable(index, onPick)
    }

    private func popover(anchor: CGRect, in s: CGSize) -> some View {
        let w = min(size * 13, s.width * 0.46), h = size * 8
        var x = anchor.maxX + size * 0.4
        if x + w > s.width { x = anchor.minX - size * 0.4 - w }
        x = max(0, min(x, s.width - w))
        let y = max(0, min(anchor.midY - h / 2, s.height - h))
        return card(width: w)
            .background(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).fill(Color(white: 0.13).opacity(0.94)))
            .overlay(RoundedRectangle(cornerRadius: size * 0.5, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
            .shadow(color: .black.opacity(0.45), radius: size * 0.8, y: size * 0.2)
            .offset(x: x, y: y)
            .animation(.spring(duration: 0.45, bounce: 0.12), value: index)
            .transition(.scale(scale: 0.9).combined(with: .opacity))
    }

    private func inspector(in s: CGSize) -> some View {
        let w = min(size * 13, s.width * 0.4)
        return card(width: w)
            .frame(width: w, height: s.height, alignment: .top)
            .background(Color(white: 0.11).opacity(0.96))
            .overlay(alignment: sidebar == .right ? .trailing : .leading) { Rectangle().fill(Color.white.opacity(0.1)).frame(width: 1) }
            .offset(x: sidebar == .right ? 0 : s.width - w)
            .transition(.move(edge: sidebar == .right ? .leading : .trailing).combined(with: .opacity))
    }

    @ViewBuilder private func opened(anchor: CGRect, in s: CGSize) -> some View {
        if isSinging {
            if open == .popover { popover(anchor: anchor, in: s) }
            if open == .inspector { inspector(in: s) }
        }
    }

    // MARK: - year

    private var eventDays: Set<Int> { Set(sungLines.map { Self.key(date(lines[$0].t)) }) }

    private func yearView(_ s: CGSize) -> some View {
        let today = date(clock.0)
        let year = Self.cal.component(.year, from: today)
        let cw = s.width / 4, ch = s.height / 3
        let busy = eventDays
        return ZStack(alignment: .topLeading) {
            ForEach(0..<12, id: \.self) { m in
                miniMonth(year: year, month: m + 1, w: cw - size * 0.7, h: ch - size * 0.4, today: today, busy: busy)
                    .offset(x: CGFloat(m % 4) * cw, y: CGFloat(m / 4) * ch)
            }
        }
    }

    private func miniMonth(year: Int, month: Int, w: CGFloat, h: CGFloat, today: Date, busy: Set<Int>) -> some View {
        let cal = Self.cal
        let first = cal.date(from: DateComponents(year: year, month: month, day: 1))!
        let lead = (cal.component(.weekday, from: first) + 5) % 7
        let n = cal.range(of: .day, in: .month, for: first)!.count
        let current = cal.isDate(first, equalTo: today, toGranularity: .month)
        let cell = max(4, min(w / 7, (h - size * 0.9) / 6))
        let todayKey = Self.key(today)
        return VStack(alignment: .leading, spacing: size * 0.2) {
            Text(first.formatted(.dateTime.month(.wide)))
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(current ? red : ink)
            ZStack(alignment: .topLeading) {
                ForEach(1...n, id: \.self) { d in
                    let k = lead + d - 1
                    let key = year * 10000 + month * 100 + d
                    let isToday = key == todayKey
                    let full = busy.contains(key)
                    Text("\(d)")
                        .font(.system(size: cell * 0.45, weight: isToday ? .bold : .regular).monospacedDigit())
                        .foregroundStyle(isToday ? Color.white : (full ? ink : dim.opacity(0.6)))
                        .frame(width: cell, height: cell)
                        .background(Circle().fill(isToday ? red : accent.opacity(full ? 0.32 : 0)).padding(cell * 0.08))
                        .offset(x: CGFloat(k % 7) * cell, y: CGFloat(k / 7) * cell)
                }
            }
            .frame(width: cell * 7, height: cell * 6, alignment: .topLeading)
        }
    }

    // MARK: - month

    private func monthView(_ s: CGSize) -> some View {
        let cal = Self.cal
        let today = date(clock.0)
        let first = cal.dateInterval(of: .month, for: today)!.start
        let lead = (cal.component(.weekday, from: first) + 5) % 7
        let n = cal.range(of: .day, in: .month, for: first)!.count
        let rows = Int(ceil(Double(lead + n) / 7))
        let head = size * 1.1
        let cw = s.width / 7, rh = (s.height - head) / CGFloat(rows)
        let symbols = Array(cal.shortWeekdaySymbols[1...]) + [cal.shortWeekdaySymbols[0]]
        let tk = lead + cal.component(.day, from: today) - 1
        let anchor = CGRect(x: CGFloat(tk % 7) * cw, y: head + CGFloat(tk / 7) * rh, width: cw, height: rh)
        let byDay = Dictionary(grouping: sungLines) { Self.key(date(lines[$0].t)) }
        let year = cal.component(.year, from: first), month = cal.component(.month, from: first)
        return ZStack(alignment: .topLeading) {
            ForEach(0..<7, id: \.self) { c in
                Text(symbols[c])
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(dim)
                    .padding(.leading, size * 0.3)
                    .frame(width: cw, alignment: .leading)
                    .offset(x: CGFloat(c) * cw)
            }
            ForEach(0..<(rows * 7), id: \.self) { k in
                let d = k - lead + 1
                let key = year * 10000 + month * 100 + d
                Group {
                    if d >= 1 && d <= n {
                        dayCell(d, isToday: k == tk, events: byDay[key] ?? [], w: cw, h: rh)
                    } else {
                        Color.clear
                    }
                }
                .frame(width: cw, height: rh, alignment: .topLeading)
                .overlay(Rectangle().stroke(Color.white.opacity(0.07), lineWidth: 0.5))
                .offset(x: CGFloat(k % 7) * cw, y: head + CGFloat(k / 7) * rh)
            }
            opened(anchor: anchor, in: s)
        }
    }

    private func dayCell(_ d: Int, isToday: Bool, events: [Int], w: CGFloat, h: CGFloat) -> some View {
        let room = max(0, Int((h - size * 1.0) / (size * 0.6)))
        var shown = Array(events.prefix(room))
        let more = events.count - shown.count
        if more > 0, room > 0 {
            shown = Array(shown.prefix(room - 1))
            if events.contains(index), !shown.contains(index) { shown[shown.count - 1 < 0 ? 0 : shown.count - 1] = index }
        }
        return VStack(alignment: .leading, spacing: size * 0.08) {
            Text("\(d)")
                .font(.system(size: size * 0.45, weight: isToday ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isToday ? Color.white : ink.opacity(0.85))
                .padding(.horizontal, size * 0.15)
                .background(Capsule().fill(isToday ? red : .clear))
                .padding(size * 0.15)
            ForEach(shown, id: \.self) { i in
                HStack(spacing: size * 0.18) {
                    Circle().fill(accent).frame(width: size * 0.2, height: size * 0.2)
                    Text(lines[i].text)
                        .font(.system(size: size * 0.34, weight: i == index ? .semibold : .regular))
                        .foregroundStyle(ink.opacity(i < index ? 0.5 : 0.9))
                        .lineLimit(1)
                }
                .padding(.horizontal, size * 0.15)
                .frame(width: w - size * 0.2, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: size * 0.12).fill(accent.opacity(i == index ? 0.5 : 0)))
                .padding(.horizontal, size * 0.1)
            }
            if more > 0, room > 0 {
                Text("\(events.count - shown.count) more")
                    .font(.system(size: size * 0.32))
                    .foregroundStyle(dim)
                    .padding(.leading, size * 0.3)
            }
        }
    }

    // MARK: - week

    private func weekView(_ s: CGSize) -> some View {
        let (at, glide) = clock
        let today = day(at)
        let start = today - ((today % 7) + 7) % 7
        let gutter = size * 2.4, head = size * 1.5
        let cw = (s.width - gutter) / 7, hh = (s.height - head) / 24
        let shown = sungLines.filter { (start..<(start + 7)).contains(day(lines[$0].t)) }
        let place: (Int) -> CGRect = { i in
            let t = lines[i].t, y0 = t - Double(day(t)) * 24
            let dur = min(end(i) - t, 24 - y0)
            return CGRect(x: gutter + CGFloat(day(t) - start) * cw + 1.5, y: head + CGFloat(y0) * hh + 1,
                          width: cw - 3, height: max(size * 0.6, CGFloat(dur) * hh - 2))
        }
        let anchor = isSinging ? place(index) : .zero
        return ZStack(alignment: .topLeading) {
            ForEach(0..<7, id: \.self) { c in
                let d = date(Double((start + c) * 24))
                let isToday = start + c == today
                HStack(spacing: size * 0.2) {
                    Text(d.formatted(.dateTime.weekday(.abbreviated))).foregroundStyle(dim)
                    Text(d.formatted(.dateTime.day()))
                        .fontWeight(isToday ? .bold : .medium)
                        .foregroundStyle(isToday ? Color.white : ink)
                        .padding(.horizontal, size * 0.15)
                        .background(Capsule().fill(isToday ? red : .clear))
                }
                .font(.system(size: size * 0.45))
                .frame(width: cw)
                .offset(x: gutter + CGFloat(c) * cw)
            }
            ForEach(Array(stride(from: 0, through: 24, by: 3)), id: \.self) { h in
                HStack(spacing: size * 0.3) {
                    Text(h == 0 || h == 24 ? "" : Self.hour(h))
                        .font(.system(size: size * 0.34).monospacedDigit())
                        .foregroundStyle(dim.opacity(0.8))
                        .frame(width: gutter - size * 0.3, alignment: .trailing)
                    Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1)
                }
                .offset(y: head + CGFloat(h) * hh - size * 0.2)
            }
            ForEach(0...7, id: \.self) { c in
                Rectangle().fill(Color.white.opacity(0.06)).frame(width: 1, height: s.height - head)
                    .offset(x: gutter + CGFloat(c) * cw, y: head)
            }
            ForEach(shown, id: \.self) { i in
                let r = place(i)
                weekBlock(i).frame(width: r.width, height: r.height).offset(x: r.minX, y: r.minY)
            }
            // now, across today's column
            let frac = at - Double(today) * 24
            HStack(spacing: 0) {
                Circle().fill(red).frame(width: size * 0.3, height: size * 0.3)
                Rectangle().fill(red).frame(height: max(1.5, size * 0.05))
            }
            .frame(width: cw + size * 0.15)
            .offset(x: gutter + CGFloat(today - start) * cw - size * 0.15, y: head + CGFloat(frac) * hh - size * 0.15)
            .animation(glide.map { .linear(duration: $0) } ?? .spring(duration: 0.5, bounce: 0), value: at)
            opened(anchor: anchor, in: s)
        }
    }

    private func weekBlock(_ i: Int) -> some View {
        let now = i == index, past = i < index
        return HStack(alignment: .top, spacing: 0) {
            Rectangle().fill(accent.opacity(past ? 0.4 : 1)).frame(width: max(2, size * 0.08))
            Text(lines[i].text)
                .font(.system(size: size * 0.34, weight: now ? .semibold : .regular))
                .foregroundStyle(ink.opacity(past ? 0.5 : 0.9))
                .padding(size * 0.12)
            Spacer(minLength: 0)
        }
        .background(accent.opacity(now ? 0.5 : 0.18))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: size * 0.12, style: .continuous).strokeBorder(Color.white.opacity(now ? 0.55 : 0)))
        .animation(.easeOut(duration: 0.3), value: now)
    }

    // MARK: - day

    /// Where the now line heads, and how long it takes to get there: to the next word (or line) from the one just
    /// sung, so it arrives as that word is due. Before the first line, it waits at the start.
    private var clock: (Double, Double?) {
        guard lines.indices.contains(index) else { return (lines.first.map { max(0, $0.t - 2) } ?? 0, nil) }
        let l = lines[index]
        let from = sung > 0 && sung <= l.words.count ? l.words[sung - 1].t : l.t
        let next = sung < l.words.count ? l.words[sung].t : (index + 1 < lines.count ? lines[index + 1].t : l.t + 4)
        let d = next - from
        return d > 0 && d < 12 ? (next, d) : (from, nil)
    }

    /// The events worth drawing in the day view: the ones near the now line.
    private var nearby: [Int] {
        let at = clock.0
        return sungLines.filter { abs(lines[$0].t - at) < 40 }
    }

    private func dayView(_ s: CGSize) -> some View {
        let gutter = size * 2.8
        let nowY = s.height * 0.4
        let (at, glide) = clock
        return ZStack(alignment: .topLeading) {
            dayGrid(width: s.width, gutter: gutter)
            ForEach(nearby, id: \.self) { i in
                dayEvent(i, width: s.width - gutter - size * 0.4)
                    .offset(x: gutter + size * 0.4, y: CGFloat(lines[i].t) * pph + 1)
            }
        }
        .frame(width: s.width, alignment: .topLeading)
        .offset(y: nowY - CGFloat(at) * pph)
        .animation(glide.map { .linear(duration: $0) } ?? .spring(duration: 0.5, bounce: 0), value: at)
        .overlay(alignment: .topLeading) { nowLine(width: s.width, gutter: gutter).offset(y: nowY) }
        .frame(width: s.width, height: s.height, alignment: .topLeading)
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                     .init(color: .black, location: 0.85), .init(color: .clear, location: 1)],
                             startPoint: .top, endPoint: .bottom))
    }

    /// An hour line every two hours; midnight carries the day's name.
    private func dayGrid(width: CGFloat, gutter: CGFloat) -> some View {
        let at = clock.0
        let marks = stride(from: max(0, (Int(at) / 2 - 12) * 2), through: Int(at) + 40, by: 2)
        return ZStack(alignment: .topLeading) {
            ForEach(Array(marks), id: \.self) { h in
                HStack(spacing: size * 0.4) {
                    Text(h % 24 == 0 ? date(Double(h)).formatted(.dateTime.weekday(.abbreviated).day()) : Self.hour(h))
                        .font(.system(size: size * 0.45, weight: h % 24 == 0 ? .bold : .medium).monospacedDigit())
                        .foregroundStyle(h % 24 == 0 ? ink : dim.opacity(0.7))
                        .frame(width: gutter, alignment: .trailing)
                    Rectangle().fill(Color.white.opacity(h % 24 == 0 ? 0.2 : 0.08)).frame(height: 1)
                }
                .offset(y: CGFloat(h) * pph - size * 0.28)
            }
            ForEach(lines.indices.filter { lines[$0].text.isEmpty && abs(lines[$0].t - at) < 40 && end($0) - lines[$0].t >= 3 }, id: \.self) { i in
                Text("Free")
                    .font(.system(size: size * 0.42, weight: .medium))
                    .foregroundStyle(dim.opacity(0.5))
                    .offset(x: gutter + size * 0.9, y: CGFloat(lines[i].t) * pph + size * 0.35)
            }
        }
        .frame(width: width, alignment: .topLeading)
    }

    private func dayEvent(_ i: Int, width: CGFloat) -> some View {
        let now = i == index
        let past = i < index
        let height = max(size * 1.9, CGFloat(end(i) - lines[i].t) * pph - 3)
        return HStack(spacing: 0) {
            Rectangle().fill(accent.opacity(past ? 0.4 : 1)).frame(width: max(2, size * 0.13))
            VStack(alignment: .leading, spacing: size * 0.12) {
                title(i, now: now, scale: now ? 0.92 : 0.7)
                Text(time(lines[i].t) + " – " + time(end(i)))
                    .font(.system(size: size * 0.45).monospacedDigit())
                    .foregroundStyle(dim.opacity(0.8))
            }
            .padding(.horizontal, size * 0.4)
            .padding(.vertical, size * 0.22)
            Spacer(minLength: 0)
        }
        .frame(width: width, height: height, alignment: .topLeading)
        .background(accent.opacity(now ? 0.32 : 0.14))
        .clipShape(RoundedRectangle(cornerRadius: size * 0.22, style: .continuous))
        .opacity(past ? 0.45 : 1)
        .pickable(i, now ? onPick : nil)
        .animation(.easeOut(duration: 0.3), value: now)
    }

    /// The event's words; while it's being sung, the words sung so far in full colour.
    private func title(_ i: Int, now: Bool, scale: CGFloat) -> some View {
        let l = lines[i]
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let lit = now ? sung : (i < index ? words.count : 0)
        return words.enumerated().reduce(Text("")) { text, w in
            text + Text(w.element.text).foregroundColor(Color(rgb: w.offset < lit ? colors.text : colors.secondary))
        }
        .font(.system(size: size * scale, weight: .semibold))
        .lineLimit(2)
    }

    /// The red line across the day, with a dot where it meets the gutter.
    private func nowLine(width: CGFloat, gutter: CGFloat) -> some View {
        HStack(spacing: 0) {
            Color.clear.frame(width: gutter + size * 0.4 - size * 0.18)
            Circle().fill(red).frame(width: size * 0.36, height: size * 0.36)
            Rectangle().fill(red).frame(height: max(1.5, size * 0.06))
        }
        .frame(width: width)
        .offset(y: -size * 0.18)
        .allowsHitTesting(false)
    }
}
