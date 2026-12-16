import LytCore
import SwiftUI

/// The notifications style (the first of the phone-screen family): each lyric line arrives as a notification
/// card at the top of a stack, pushing the earlier ones down, where they dim and fade out. A card shows our own
/// icon, "Hook" for lines that come back in the song or "Verse" for the rest, how long ago it arrived (counted
/// from the song), and the line, its words filling in as they're sung. Our own colours and layout, close to the
/// platform's feel without copying its screens. Only transforms and opacity animate; the body redraws when a
/// word is due.
struct NotificationStyle: View {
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

    private var size: CGFloat { base * 0.42 }
    private let keep = 5

    var body: some View {
        GeometryReader { geo in
            let width = min(geo.size.width * 0.66, size * 26)
            VStack(spacing: size * 0.55) {
                ForEach(shown, id: \.self) { i in
                    card(i)
                        .frame(width: width)
                        .scaleEffect(i == index ? 1 : 0.97)
                        .opacity(i == index ? 1 : max(0.25, 0.82 - Double(rank(i)) * 0.14))
                        .transition(.asymmetric(
                            insertion: .move(edge: .top).combined(with: .opacity).combined(with: .scale(scale: 0.92, anchor: .top)),
                            removal: .opacity))
                }
            }
            .padding(.top, max(geo.size.height * 0.14, 56))
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .mask(LinearGradient(stops: [.init(color: .black, location: 0.7), .init(color: .clear, location: 0.98)],
                                 startPoint: .top, endPoint: .bottom))
            .animation(.spring(duration: 0.5, bounce: 0.18), value: index)
        }
    }

    /// The newest first: the current line, then the sung lines before it (gaps only while current).
    private var shown: [Int] {
        guard index >= 0, !lines.isEmpty else { return [] }
        var out: [Int] = []
        var i = min(index, lines.count - 1)
        while i >= 0, out.count < keep {
            if !lines[i].text.isEmpty || i == index { out.append(i) }
            i -= 1
        }
        return out
    }

    private func rank(_ i: Int) -> Int { shown.firstIndex(of: i) ?? 0 }

    private func card(_ i: Int) -> some View {
        let l = lines[i]
        let now = i == index
        let hook = plan.repeated.indices.contains(i) && plan.repeated[i]
        return HStack(alignment: .top, spacing: size * 0.7) {
            icon(hook: hook)
            VStack(alignment: .leading, spacing: size * 0.2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(l.text.isEmpty ? "Instrumental" : (hook ? "Hook" : "Verse"))
                        .font(.system(size: size * 0.82, weight: .semibold))
                        .foregroundStyle(Color(rgb: colors.text))
                    Spacer(minLength: size)
                    Text(ago(i))
                        .font(.system(size: size * 0.72))
                        .foregroundStyle(Color(rgb: colors.secondary))
                        .monospacedDigit()
                }
                if l.text.isEmpty {
                    BreathingDots(color: colors.secondary, size: size * 0.6)
                        .padding(.vertical, size * 0.2)
                } else {
                    body(l, now: now)
                }
            }
        }
        .padding(.horizontal, size * 0.85)
        .padding(.vertical, size * 0.75)
        .background(
            RoundedRectangle(cornerRadius: size * 1.15, style: .continuous)
                .fill(Color(red: 0.13, green: 0.135, blue: 0.15).opacity(0.92))
                .overlay(RoundedRectangle(cornerRadius: size * 1.15, style: .continuous)
                    .stroke(.white.opacity(now ? 0.14 : 0.07), lineWidth: 1))
                .shadow(color: .black.opacity(0.35), radius: size * 0.8, y: size * 0.3))
        .pickable(i, l.text.isEmpty ? nil : onPick)
    }

    private func body(_ l: LyricLine, now: Bool) -> some View {
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let lit = now ? min(sung, words.count) : words.count
        return FlowLeft(spacing: size * 0.3, lineSpacing: size * 0.12) {
            ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                Text(w.text.trimmingCharacters(in: .whitespaces))
                    .font(LyricType.font(font, size: size))
                    .fontWeight(.regular)
                    .foregroundStyle(Color(rgb: colors.text).opacity(j < lit ? 1 : 0.32))
                    .animation(now ? .easeOut(duration: 0.18) : nil, value: lit)
            }
        }
    }

    /// Our own icon: a rounded square in the highlight colour with a note, or a loop for the hook.
    private func icon(hook: Bool) -> some View {
        let d = size * 1.9
        return RoundedRectangle(cornerRadius: d * 0.26, style: .continuous)
            .fill(LinearGradient(colors: [Color(rgb: colors.highlight), Color(rgb: colors.highlight.mix(RGB(0, 0, 0), 0.35))],
                                 startPoint: .top, endPoint: .bottom))
            .frame(width: d, height: d)
            .overlay(Image(systemName: hook ? "repeat" : "music.note")
                .font(.system(size: d * 0.46, weight: .semibold))
                .foregroundStyle(.white))
    }

    /// "now" for the line being sung, then minutes back from it, counted in song time.
    private func ago(_ i: Int) -> String {
        guard i != index, index < lines.count else { return "now" }
        let m = Int((lines[index].t - lines[i].t) / 60)
        return m < 1 ? "now" : "\(m)m ago"
    }
}
