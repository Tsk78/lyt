import LytCore
import SwiftUI

/// The payments style (phone-screen family): each lyric line is a money transfer in our own design. A card shows
/// who it's to ("Verse", or "Hook" for lines that come back), an amount that counts up word by word as the line is
/// sung, the line itself as the note, and "Sending…" turning to "Sent" when the line is done. Finished lines drop
/// into an activity list below. The amounts are made up from the words (a little per word, the same every time),
/// never anything real. No payment service's name or look. Only transforms, opacity and the number roll animate;
/// the body redraws when a word is due.
struct PaymentStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// Worked out once per song, not on every word.
    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    private var size: CGFloat { base * 0.4 }
    static let card = RGB(0.115, 0.12, 0.135)

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.6, size * 24)
            VStack(spacing: size * 1.1) {
                if index >= 0, index < lines.count {
                    current(index)
                        .frame(width: width)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .move(edge: .bottom).combined(with: .opacity).animation(.spring(duration: 0.5, bounce: 0.15).delay(0.1)),
                            removal: .opacity.combined(with: .scale(scale: 0.94)).animation(.easeIn(duration: 0.18))))
                }
                activity.frame(width: width)
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(duration: 0.45, bounce: 0.1), value: index)
        }
    }

    // MARK: - the transfer being sung

    private func current(_ i: Int) -> some View {
        let l = lines[i]
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let lit = min(sung, words.count)
        let done = !l.text.isEmpty && lit >= words.count
        return VStack(spacing: size * 0.6) {
            HStack(spacing: size * 0.5) {
                avatar(i, d: size * 1.7)
                VStack(alignment: .leading, spacing: 2) {
                    Text(l.text.isEmpty ? "Waiting" : "To \(who(i))")
                        .font(.system(size: size * 0.85, weight: .semibold))
                        .foregroundStyle(Color(rgb: colors.text))
                    Text("Line \(i + 1)")
                        .font(.system(size: size * 0.68))
                        .foregroundStyle(Color(rgb: colors.secondary))
                }
                Spacer()
                status(empty: l.text.isEmpty, done: done)
            }
            if l.text.isEmpty {
                BreathingDots(color: colors.secondary, size: size * 0.7)
                    .frame(height: size * 3.2)
            } else {
                Text(Self.amount(Self.cents(l.text, words: lit)))
                    .font(.system(size: size * 2.9, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Color(rgb: done ? colors.highlight : colors.text))
                    .contentTransition(.numericText())
                    .animation(.snappy(duration: 0.25), value: lit)
                    .frame(maxWidth: .infinity)
                // the note: the line, filling in word by word
                FlowLeft(spacing: size * 0.32, lineSpacing: size * 0.14) {
                    ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                        Text(w.text.trimmingCharacters(in: .whitespaces))
                            .font(LyricType.font(font, size: size * 1.05))
                            .fontWeight(.medium)
                            .foregroundStyle(Color(rgb: colors.text).opacity(j < lit ? 1 : 0.3))
                            .animation(.easeOut(duration: 0.18), value: lit)
                    }
                }
                .padding(.horizontal, size * 0.8)
                .padding(.vertical, size * 0.55)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: size * 0.7, style: .continuous).fill(.white.opacity(0.06)))
                .pickable(i, onPick)
            }
        }
        .padding(size * 1.1)
        .background(
            RoundedRectangle(cornerRadius: size * 1.3, style: .continuous)
                .fill(Color(rgb: Self.card).opacity(0.94))
                .overlay(RoundedRectangle(cornerRadius: size * 1.3, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 1))
                .shadow(color: .black.opacity(0.4), radius: size, y: size * 0.4))
    }

    @ViewBuilder
    private func status(empty: Bool, done: Bool) -> some View {
        let label = empty ? "Pending" : (done ? "Sent" : "Sending…")
        HStack(spacing: size * 0.25) {
            if done { Image(systemName: "checkmark").font(.system(size: size * 0.6, weight: .bold)) }
            Text(label).font(.system(size: size * 0.7, weight: .semibold))
        }
        .foregroundStyle(done ? Color(rgb: Self.card) : Color(rgb: colors.secondary))
        .padding(.horizontal, size * 0.55).padding(.vertical, size * 0.25)
        .background(Capsule().fill(done ? Color(rgb: colors.highlight) : .white.opacity(0.08)))
        .animation(.spring(duration: 0.3, bounce: 0.3), value: done)
    }

    // MARK: - earlier lines

    /// The three sung lines before the current one, newest first.
    private var history: [Int] {
        guard index > 0 else { return [] }
        return (0..<min(index, lines.count)).reversed().filter { !lines[$0].text.isEmpty }.prefix(3).map { $0 }
    }

    private var activity: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !history.isEmpty {
                Text("Activity")
                    .font(.system(size: size * 0.7, weight: .semibold))
                    .foregroundStyle(Color(rgb: colors.secondary))
                    .padding(.bottom, size * 0.4)
            }
            ForEach(Array(history.enumerated()), id: \.element) { k, i in
                HStack(spacing: size * 0.5) {
                    avatar(i, d: size * 1.25)
                    Text(lines[i].text)
                        .font(LyricType.font(font, size: size * 0.82))
                        .fontWeight(.regular)
                        .foregroundStyle(Color(rgb: colors.text))
                        .lineLimit(1)
                    Spacer(minLength: size)
                    Text("−" + Self.amount(Self.cents(lines[i].text, words: .max)))
                        .font(.system(size: size * 0.82, weight: .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(Color(rgb: colors.secondary))
                }
                .padding(.vertical, size * 0.35)
                .opacity(1 - Double(k) * 0.28)
                .pickable(i, onPick)
                .transition(.move(edge: .top).combined(with: .opacity))
                if k < history.count - 1 { Divider().opacity(0.4) }
            }
        }
        .padding(.horizontal, size * 0.3)
    }

    // MARK: - parts

    private func who(_ i: Int) -> String {
        plan.repeated.indices.contains(i) && plan.repeated[i] ? "Hook" : "Verse"
    }

    private func avatar(_ i: Int, d: CGFloat) -> some View {
        let hook = who(i) == "Hook" && !lines[i].text.isEmpty
        let c = hook ? colors.highlight : colors.secondary
        return Circle()
            .fill(LinearGradient(colors: [Color(rgb: c), Color(rgb: c.mix(RGB(0, 0, 0), 0.45))], startPoint: .top, endPoint: .bottom))
            .frame(width: d, height: d)
            .overlay(Text(lines[i].text.isEmpty ? "·" : (hook ? "H" : "V"))
                .font(.system(size: d * 0.44, weight: .bold, design: .rounded))
                .foregroundStyle(.white))
    }

    /// A made-up amount for the first `words` words of a line: about a unit a word, with cents taken from the
    /// line's own words, so a line always "costs" the same, wherever it comes back in the song.
    static func cents(_ text: String, words: Int) -> Int {
        let parts = text.lowercased().split(separator: " ")
        return parts.prefix(max(0, words)).enumerated().reduce(0) { sum, w in
            // FNV-1a: stable across launches, unlike hashValue
            var h: UInt64 = 0xcbf2_9ce4_8422_2325
            for b in w.element.utf8 { h = (h ^ UInt64(b)) &* 0x100_0000_01b3 }
            return sum + 60 + Int((h &+ UInt64(w.offset)) % 140)
        }
    }

    static func amount(_ cents: Int) -> String {
        let code = Locale.current.currency?.identifier ?? "USD"
        return (Double(cents) / 100).formatted(.currency(code: code))
    }
}
