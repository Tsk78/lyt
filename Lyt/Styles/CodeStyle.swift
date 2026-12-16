import LytCore
import SwiftUI

/// The typed-code style: the song typed into a plain editor. Monospaced lines with line numbers in a gutter;
/// each word is typed in, left to right, as it's sung, behind a blinking block caret. Small common words are
/// tinted like keywords and instrumental gaps become comments, so it reads like code. Lines already typed scroll
/// up and dim. Typing is a mask scaled from the left, so only transforms and opacity animate; the body redraws
/// when a word is due.
struct CodeStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    @State private var blink = false

    /// Code is monospaced whatever font is chosen; the size follows the Size setting.
    private var size: CGFloat { base * 0.5 }
    private let keep = 11

    var body: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: size * 0.55) {
                ForEach(shown, id: \.self) { i in
                    row(i, width: geo.size.width * 0.8)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width * 0.8, alignment: .leading)
            .frame(width: geo.size.width, height: geo.size.height * 0.62, alignment: .bottom)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0.02), .init(color: .black, location: 0.3)],
                                 startPoint: .top, endPoint: .bottom))
            .animation(.spring(duration: 0.4, bounce: 0.05), value: index)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.55).repeatForever(autoreverses: true)) { blink = true }
        }
    }

    /// The lines typed so far, the current one last.
    private var shown: [Int] {
        guard index >= 0, !lines.isEmpty else { return [] }
        let hi = min(index, lines.count - 1)
        return Array(max(0, hi - keep + 1)...hi)
    }

    private var gutter: CGFloat { size * 0.62 * CGFloat(max(2, String(lines.count).count)) + size * 1.2 }

    private func row(_ i: Int, width: CGFloat) -> some View {
        let now = i == index
        return HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("\(i + 1)")
                .font(.system(size: size * 0.78, design: .monospaced))
                .foregroundStyle(Color(rgb: now ? colors.text : colors.secondary).opacity(now ? 0.8 : 0.45))
                .frame(width: gutter - size * 1.2, alignment: .trailing)
                .padding(.trailing, size * 1.2)
            if lines[i].text.isEmpty {
                HStack(spacing: size * 0.4) {
                    Text("// ···")
                        .font(.system(size: size, design: .monospaced))
                        .foregroundStyle(Color(rgb: colors.secondary).opacity(0.75))
                    if now { caret }
                }
            } else {
                words(i, now: now)
                    .pickable(i, onPick)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, size * 0.12)
        .background(alignment: .leading) {
            // the line being typed has a faint bar behind it, like an editor's current line
            Rectangle().fill(Color.white.opacity(now ? 0.05 : 0)).padding(.horizontal, -size * 0.6)
        }
        .opacity(now ? 1 : max(0.35, 0.8 - Double(index - i) * 0.05))
    }

    private func words(_ i: Int, now: Bool) -> some View {
        let l = lines[i]
        let list = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let typed = now ? min(sung, list.count) : list.count
        return FlowLeft(spacing: size * 0.6, lineSpacing: size * 0.3) {
            ForEach(Array(list.enumerated()), id: \.offset) { j, w in
                let word = w.text.trimmingCharacters(in: .whitespaces)
                let done = j < typed
                Text(word)
                    .font(.system(size: size, weight: now ? .medium : .regular, design: .monospaced))
                    .foregroundStyle(tint(word))
                    // typed in from the left, a little faster for short words
                    .mask(alignment: .leading) {
                        Rectangle().scaleEffect(x: done ? 1 : 0.001, anchor: .leading)
                            .animation(now ? .linear(duration: min(0.24, 0.035 * Double(word.count))) : nil, value: typed)
                    }
                    .overlay(alignment: j == typed - 1 ? .trailing : .leading) {
                        if now && (j == typed - 1 || (typed == 0 && j == 0)) {
                            caret.offset(x: typed == 0 ? -size * 0.05 : size * 0.7)
                        }
                    }
            }
        }
    }

    private var caret: some View {
        Rectangle()
            .fill(Color(rgb: colors.highlight))
            .frame(width: size * 0.55, height: size * 1.15)
            .opacity(blink ? 0.15 : 0.9)
    }

    /// Small, common words read like keywords; the rest like names; punctuation like operators.
    private func tint(_ word: String) -> Color {
        let bare = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
        if bare.isEmpty { return Color(rgb: colors.secondary) }
        if Self.keywords.contains(bare) { return Color(rgb: colors.highlight) }
        return Color(rgb: colors.text)
    }

    static let keywords: Set<String> = [
        "i", "you", "me", "my", "your", "we", "us", "the", "a", "an", "and", "or", "but", "if", "when", "then",
        "to", "in", "on", "of", "for", "by", "with", "at", "is", "be", "so", "no", "not", "all", "it", "this",
        "that", "i'll", "i'm", "don't", "can't", "let", "while", "every",
    ]
}
