import LytCore
import SwiftUI

/// The notifications style (the first of the phone-screen family): the song as the notifications coming in on a
/// screen one evening. Each section is a conversation with one person, so its lines arrive as their messages, stacked
/// into one thread ("2 more from Noor"); now and then a line comes as a reminder that ticks itself off when it's sung,
/// or as a note. The hook is its own notification: each time it comes back, that card jumps back to the top with its
/// count going up instead of a new card. A message shows the other person typing until its first word; one message a
/// section is sent with a misheard word, then corrected and marked "Edited". Gaps silence notifications.
///
/// The screen changes with the section: a lock screen with the clock over the list (each section clears the last
/// one's notifications away), a desktop with banners sliding in at the top right, or a single pile at the bottom with
/// the newest on top. Cards arrive a different way line to line. Our own senders, icons and layout, no one's real
/// screens; the clock runs one minute to each second of song.
struct NotificationStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    private var size: CGFloat { base * 0.42 }
    private var ink: Color { Color(rgb: colors.text) }
    private var dim: Color { Color(rgb: colors.secondary) }
    private var accent: Color { Color(rgb: colors.highlight) }
    private let cardFill = Color(red: 0.13, green: 0.135, blue: 0.15).opacity(0.93)

    // MARK: - what each line is

    enum Kind: String { case message, reminder, note, hook, gap }
    struct Info {
        var kind: Kind
        var sender: String
        /// A line that comes back in the song: its copies share one card, which counts them.
        var again = false
        /// Lines with the same group share one card.
        var group: String
        /// A word sent wrong and then corrected: its place in the line and the wrong word.
        var wrong: (at: Int, word: String)?
    }

    @MainActor private static var cached: (lines: [LyricLine], info: [Info])?
    private var info: [Info] {
        if let c = Self.cached, c.lines == lines { return c.info }
        let i = Self.describe(lines, plan: ThreadPlan(lines: lines))
        Self.cached = (lines, i)
        return i
    }

    private static func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    private static let senders = ["Noor", "Sam", "Ava", "Jules", "Theo", "Mira", "Kai"]

    private static func words(_ l: LyricLine) -> [String] {
        (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    static func describe(_ lines: [LyricLine], plan: ThreadPlan) -> [Info] {
        let vocab = Array(Set(lines.flatMap { words($0) }.map { $0.lowercased().filter(\.isLetter) }.filter { $0.count > 2 })).sorted()
        var out: [Info] = []
        var senderOf: [Int: String] = [:]
        var lastSender = "", lastKind: Kind? = nil
        var corrected: Set<Int> = []
        for (i, l) in lines.enumerated() {
            if l.text.isEmpty { out.append(Info(kind: .gap, sender: "", group: "gap\(i)")); continue }
            let sec = plan.section[i]
            let sender: String
            if let s = senderOf[sec] { sender = s } else {
                var k = roll(sec, 1, senders.count)
                if senders[k] == lastSender { k = (k + 1) % senders.count }
                sender = senders[k]
                senderOf[sec] = sender
                lastSender = sender
            }
            var kind: Kind = [.message, .message, .message, .reminder, .note][roll(i, 2, 5)]
            if kind != .message, kind == lastKind { kind = .message }
            lastKind = kind
            var wrong: (Int, String)? = nil
            let ws = words(l)
            if kind == .message, !plan.repeated[i], !corrected.contains(sec), ws.count >= 3, roll(i, 3, 2) == 0 {
                let k = 1 + roll(i, 4, ws.count - 2)
                let w = ws[k].lowercased().filter(\.isLetter)
                let options = vocab.filter { $0.first == w.first && $0 != w }
                if !options.isEmpty {
                    var pick = options[roll(i, 5, options.count)]
                    if ws[k].first?.isUppercase ?? false { pick = pick.capitalized }
                    wrong = (k, pick)
                    corrected.insert(sec)
                }
            }
            // a line that comes back keeps its first kind and sender, and joins its first card
            if plan.repeated[i] {
                let key = "again:" + l.text.lowercased()
                if let first = out.first(where: { $0.group == key }) {
                    out.append(first)
                } else {
                    out.append(Info(kind: kind, sender: sender, again: true, group: key, wrong: nil))
                }
                continue
            }
            let group = kind == .message ? "message:\(sender):\(sec)" : "\(kind.rawValue):\(i)"
            out.append(Info(kind: kind, sender: sender, group: group, wrong: wrong))
        }
        return out
    }

    // MARK: - time

    private var isGap: Bool { lines.indices.contains(index) && lines[index].text.isEmpty }

    /// Song time of the last word heard.
    private var heard: Double {
        guard lines.indices.contains(index) else { return 0 }
        let l = lines[index]
        return sung > 0 && sung <= l.words.count ? l.words[sung - 1].t : l.t
    }

    /// One minute of the evening to each second of song, from 9:37 pm.
    private func clock(_ t: Double) -> String {
        let m = 21 * 60 + 37 + Int(max(0, t))
        return String(format: "%d:%02d", (m / 60) % 24, m % 60)
    }

    private func ago(_ i: Int) -> String {
        guard i != index, lines.indices.contains(index) else { return "now" }
        let m = Int(lines[index].t - lines[i].t)
        return m < 1 ? "now" : "\(m)m ago"
    }

    // MARK: - layout

    /// The screen this section: a lock screen, a desktop's corner, or a single pile.
    private enum Layout: Int { case lock, desktop, pile }
    private var layout: Layout { Layout(rawValue: SectionLayout.pick(lines, index: index, salt: 66, of: 3))! }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let lay = layout
            ZStack {
                switch lay {
                case .lock: lock(s).transition(.opacity)
                case .desktop: desktop(s).transition(.opacity)
                case .pile: pile(s).transition(.opacity)
                }
            }
            .frame(width: s.width, height: s.height)
            .animation(.spring(duration: 0.55, bounce: 0.16), value: index)
            .animation(.easeInOut(duration: 0.8), value: lay)
        }
    }

    private struct Stack: Identifiable { let id: String; var lines: [Int] }

    /// Notifications grouped into cards, the most recent first, from line `start` up to the line being sung.
    private func stacks(from start: Int, limit: Int) -> [Stack] {
        guard lines.indices.contains(index) else { return [] }
        let info = info
        var out: [Stack] = []
        var i = index
        while i >= max(0, start) {
            let n = info[i]
            if n.kind == .gap, i != index { i -= 1; continue }
            if let k = out.firstIndex(where: { $0.id == n.group }) {
                out[k].lines.append(i)
            } else {
                if out.count == limit { break }
                out.append(Stack(id: n.group, lines: [i]))
            }
            i -= 1
        }
        return out
    }

    /// The first line of this section (a gap shows only itself: everything before it has been cleared).
    private var sectionStart: Int {
        guard lines.indices.contains(index) else { return 0 }
        if isGap { return index }
        return ((0..<index).last { lines[$0].text.isEmpty } ?? -1) + 1
    }

    /// How a card comes in: dropping from the top, sliding in from the side, or popping up.
    private func arrival(_ line: Int) -> AnyTransition {
        let insertion: AnyTransition = switch Self.roll(line, 7, 3) {
        case 0: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92, anchor: .top))
        case 1: .move(edge: .trailing).combined(with: .opacity)
        default: .scale(scale: 0.7).combined(with: .opacity)
        }
        return .asymmetric(insertion: insertion, removal: .move(edge: .leading).combined(with: .opacity))
    }

    private func lock(_ s: CGSize) -> some View {
        let width = min(s.width * 0.62, size * 25)
        return VStack(spacing: size * 0.55) {
            VStack(spacing: 0) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.75))
                Text(clock(heard))
                    .font(.system(size: size * 4.2, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink.opacity(0.9))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: clock(heard))
            }
            .padding(.bottom, size * 0.5)
            ForEach(stacks(from: sectionStart, limit: 4)) { st in
                stackCard(st, width: width)
                    .transition(arrival(st.lines[0]))
            }
            Spacer(minLength: 0)
        }
        .padding(.top, max(s.height * 0.08, 44))
        .frame(width: s.width, height: s.height, alignment: .top)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0.78), .init(color: .clear, location: 0.98)],
                             startPoint: .top, endPoint: .bottom))
    }

    private func desktop(_ s: CGSize) -> some View {
        let width = min(s.width * 0.42, size * 20)
        let slide = AnyTransition.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                             removal: .move(edge: .trailing).combined(with: .opacity))
        return ZStack {
            // a clock on the desktop, bottom left
            VStack(alignment: .leading, spacing: 0) {
                Text(clock(heard))
                    .font(.system(size: size * 3.4, weight: .thin))
                    .monospacedDigit()
                    .contentTransition(.numericText())
                    .animation(.snappy, value: clock(heard))
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(dim)
            }
            .foregroundStyle(ink.opacity(0.8))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, s.width * 0.07)
            .padding(.bottom, s.height * 0.09)
            VStack(alignment: .trailing, spacing: size * 0.45) {
                ForEach(stacks(from: 0, limit: 3)) { st in
                    stackCard(st, width: width, compact: true).transition(slide)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(.top, max(s.height * 0.1, 52))
            .padding(.trailing, size * 1.1)
        }
    }

    /// The newest lines, newest first, one card each.
    private func recent(_ n: Int) -> [Int] {
        guard lines.indices.contains(index) else { return [] }
        return Array((0...index).reversed().filter { !lines[$0].text.isEmpty || $0 == index }.prefix(n))
    }

    private func pile(_ s: CGSize) -> some View {
        let width = min(s.width * 0.6, size * 24)
        let shown = recent(3)
        let total = (0...max(0, min(index, lines.count - 1))).filter { !lines.isEmpty && !lines[$0].text.isEmpty }.count
        return ZStack {
            // the clock big and to the left, the pile at the bottom
            VStack(alignment: .leading, spacing: 0) {
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.system(size: size * 0.8, weight: .semibold))
                    .foregroundStyle(ink.opacity(0.7))
                Text(clock(heard))
                    .font(.system(size: size * 5.2, weight: .heavy, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(ink.opacity(0.85))
                    .contentTransition(.numericText())
                    .animation(.snappy, value: clock(heard))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.leading, s.width * 0.1)
            .padding(.top, max(s.height * 0.1, 52))
            VStack(spacing: size * 0.5) {
                ZStack(alignment: .top) {
                    ForEach(Array(shown.enumerated()), id: \.element) { k, i in
                        card(i, count: 1, compact: false, ghost: k > 0)
                            .frame(width: width)
                            .scaleEffect(1 - CGFloat(k) * 0.07, anchor: .bottom)
                            .offset(y: CGFloat(k) * size * 0.85)
                            .brightness(k == 0 ? 0 : 0.04 * Double(k))
                            .opacity(k == 0 ? 1 : 0.9 - Double(k) * 0.25)
                            .zIndex(Double(-k))
                            .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
                    }
                }
                if total > 3 {
                    Text("\(total - 3) more")
                        .font(.system(size: size * 0.62, weight: .medium))
                        .foregroundStyle(dim)
                        .padding(.top, size * 1.1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, s.height * 0.14)
        }
    }

    // MARK: - cards

    /// A card for a group, with the group's older notifications peeking out underneath.
    private func stackCard(_ st: Stack, width: CGFloat, compact: Bool = false) -> some View {
        let behind = min(2, st.lines.count - 1)
        return card(st.lines[0], count: st.lines.count, compact: compact)
            .frame(width: width)
            .background(alignment: .bottom) {
                ZStack(alignment: .bottom) {
                    ForEach(0..<behind, id: \.self) { k in
                        RoundedRectangle(cornerRadius: size * 1.1, style: .continuous)
                            .fill(cardFill.opacity(0.7 - Double(k) * 0.25))
                            .frame(width: width * (0.94 - CGFloat(k) * 0.05), height: size * 2)
                            .offset(y: size * 0.36 * CGFloat(k + 1))
                    }
                }
            }
            .padding(.bottom, size * 0.36 * CGFloat(behind))
    }

    @ViewBuilder private func card(_ i: Int, count: Int, compact: Bool, ghost: Bool = false) -> some View {
        let n = info[i]
        if n.kind == .gap {
            silenced
        } else {
            let live = i == index
            HStack(alignment: .top, spacing: size * 0.6) {
                icon(n, line: i)
                VStack(alignment: .leading, spacing: size * 0.18) {
                    HStack(alignment: .firstTextBaseline, spacing: size * 0.3) {
                        Text(title(n))
                            .font(.system(size: size * 0.8, weight: .semibold))
                            .foregroundStyle(ink)
                        if edited(i) {
                            Text("Edited").font(.system(size: size * 0.6)).foregroundStyle(dim)
                        }
                        Spacer(minLength: size * 0.5)
                        Text(ago(i))
                            .font(.system(size: size * 0.64))
                            .foregroundStyle(dim)
                            .monospacedDigit()
                    }
                    if n.kind == .message, live, sung == 0 {
                        typing
                    } else {
                        message(i, live: live)
                    }
                    if let more = more(n, count) {
                        Text(more).font(.system(size: size * 0.6)).foregroundStyle(dim)
                    }
                }
            }
            .opacity(ghost ? 0 : 1)
            .padding(.horizontal, size * 0.8)
            .padding(.vertical, size * (compact ? 0.55 : 0.72))
            .background(
                RoundedRectangle(cornerRadius: size * 1.1, style: .continuous)
                    .fill(cardFill)
                    .overlay(RoundedRectangle(cornerRadius: size * 1.1, style: .continuous)
                        .stroke(.white.opacity(live ? 0.15 : 0.07), lineWidth: 1))
                    .shadow(color: .black.opacity(0.35), radius: size * 0.8, y: size * 0.3))
            .pickable(i, onPick)
        }
    }

    private func title(_ n: Info) -> String {
        switch n.kind {
        case .message: n.sender
        case .reminder: "Reminder"
        case .note: "Note"
        case .hook: "Hook"
        case .gap: "Silenced"
        }
    }

    private func more(_ n: Info, _ count: Int) -> String? {
        guard count > 1 else { return nil }
        if n.again {
            return switch n.kind {
            case .message: "Sent \(count) times"
            case .reminder: "Repeats · \(count) times"
            default: "Edited \(count) times"
            }
        }
        return n.kind == .message ? "\(count - 1) more from \(n.sender)" : nil
    }

    private func edited(_ i: Int) -> Bool {
        guard let w = info[i].wrong else { return false }
        return i != index || sung > w.at + 1
    }

    /// The line, its words lighting as they're sung; a misheard word stands in while it's the last one sung.
    private func message(_ i: Int, live: Bool) -> some View {
        var ws = Self.words(lines[i])
        let lit = live ? min(sung, ws.count) : ws.count
        var fixed: Int? = nil
        if let w = info[i].wrong, w.at < ws.count {
            if live, sung == w.at + 1 { ws[w.at] = w.word } else if live, sung > w.at + 1 { fixed = w.at }
        }
        let reminder = info[i].kind == .reminder
        let done = !live || sung >= ws.count
        return FlowLeft(spacing: size * 0.28, lineSpacing: size * 0.12) {
            ForEach(Array(ws.enumerated()), id: \.offset) { j, w in
                Text(w)
                    .font(LyricType.font(font, size: size * 0.95))
                    .foregroundStyle(j == fixed ? accent : ink.opacity(j < lit ? (reminder && done && !live ? 0.55 : 1) : 0.3))
                    .strikethrough(reminder && done && !live, color: dim)
                    .contentTransition(.opacity)
                    .animation(.easeOut(duration: 0.2), value: w)
                    .animation(live ? .easeOut(duration: 0.18) : nil, value: lit)
            }
        }
    }

    private var typing: some View {
        BreathingDots(color: colors.secondary, size: size * 0.5)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.3)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .padding(.vertical, size * 0.1)
    }

    private var silenced: some View {
        HStack(spacing: size * 0.5) {
            Image(systemName: "moon.fill")
                .font(.system(size: size * 0.8))
                .foregroundStyle(Color(red: 0.62, green: 0.58, blue: 1))
            VStack(alignment: .leading, spacing: 1) {
                Text("Silenced").font(.system(size: size * 0.75, weight: .semibold)).foregroundStyle(ink)
                Text("Instrumental · notifications held").font(.system(size: size * 0.6)).foregroundStyle(dim)
            }
        }
        .padding(.horizontal, size * 0.9)
        .padding(.vertical, size * 0.5)
        .background(Capsule().fill(cardFill))
    }

    // MARK: - icons

    private func icon(_ n: Info, line i: Int) -> some View {
        baseIcon(n, line: i)
            .overlay(alignment: .bottomTrailing) {
                if n.again {
                    Image(systemName: "repeat")
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(size * 0.14)
                        .background(Circle().fill(accent))
                        .overlay(Circle().stroke(cardFill, lineWidth: 2))
                        .offset(x: size * 0.2, y: size * 0.2)
                }
            }
    }

    @ViewBuilder private func baseIcon(_ n: Info, line i: Int) -> some View {
        let d = size * 1.8
        switch n.kind {
        case .message:
            let hue = Double(abs(n.sender.unicodeScalars.reduce(0) { $0 &* 31 &+ Int($1.value) }) % 360) / 360
            Circle()
                .fill(LinearGradient(colors: [Color(hue: hue, saturation: 0.35, brightness: 0.72), Color(hue: hue, saturation: 0.45, brightness: 0.5)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: d, height: d)
                .overlay(Text(String(n.sender.prefix(1))).font(.system(size: d * 0.45, weight: .semibold, design: .rounded)).foregroundStyle(.white))
        case .reminder:
            let done = i != index || sung >= Self.words(lines[i]).count
            ZStack {
                Circle().strokeBorder(accent, lineWidth: max(1.5, d * 0.07))
                Circle().fill(accent).padding(d * 0.16).scaleEffect(done ? 1 : 0.01).opacity(done ? 1 : 0)
                Image(systemName: "checkmark").font(.system(size: d * 0.32, weight: .bold)).foregroundStyle(.white).opacity(done ? 1 : 0)
            }
            .frame(width: d * 0.8, height: d * 0.8)
            .frame(width: d, height: d)
            .animation(.spring(duration: 0.35, bounce: 0.4), value: done)
        case .note:
            RoundedRectangle(cornerRadius: d * 0.26, style: .continuous)
                .fill(Color(rgb: colors.secondary.mix(RGB(0.95, 0.8, 0.35), 0.6)))
                .frame(width: d, height: d)
                .overlay(Image(systemName: "note.text").font(.system(size: d * 0.44, weight: .semibold)).foregroundStyle(.white))
        case .hook, .gap:
            RoundedRectangle(cornerRadius: d * 0.26, style: .continuous)
                .fill(LinearGradient(colors: [accent, Color(rgb: colors.highlight.mix(RGB(0, 0, 0), 0.35))], startPoint: .top, endPoint: .bottom))
                .frame(width: d, height: d)
                .overlay(Image(systemName: "repeat").font(.system(size: d * 0.44, weight: .semibold)).foregroundStyle(.white))
        }
    }
}
