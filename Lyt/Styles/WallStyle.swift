import LytCore
import SwiftUI

/// The wall style: the song as big lines of type on a wall seen at an angle. The wall slides so the line being
/// sung sits in the middle, its words lighting up as they're sung; lines further away recede, dim and soften.
/// The whole wall sways slowly. Movement is transforms, opacity and blur only; the body redraws when a word is due.
struct WallStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    @State private var sway = false

    /// Lines kept on the wall either side of the current one.
    private let before = 6, after = 7
    private var size: CGFloat { base * 1.15 }
    private var row: CGFloat { size * 1.32 }
    private var at: Int { max(index, 0) }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                ForEach(window, id: \.self) { i in
                    line(i)
                        .frame(width: geo.size.width * 0.9, height: row, alignment: .leading)
                        .pickable(i, lines[i].text.isEmpty ? nil : onPick)
                        .scaleEffect(i == index ? 1 : 0.9, anchor: .leading)
                        .opacity(fade(i))
                        .blur(radius: CGFloat(min(abs(i - at), 4)) * size * 0.012)
                        .offset(y: CGFloat(i - at) * row)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width * 0.9, height: row, alignment: .topLeading)
            .position(x: geo.size.width * 0.5, y: geo.size.height * 0.5)
            .animation(.spring(duration: 0.6, bounce: 0.08), value: index)
            // the wall: its right side turned away from you and tipped back a little, swaying slowly
            .rotation3DEffect(.degrees(sway ? 18 : 24), axis: (x: 0.18, y: 1, z: 0), anchor: .leading, perspective: 0.55)
            .rotation3DEffect(.degrees(sway ? -2 : 2), axis: (x: 0, y: 0, z: 1))
            .offset(x: geo.size.width * 0.02)
        }
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) { sway = true }
        }
    }

    private var window: [Int] {
        guard !lines.isEmpty else { return [] }
        let lo = max(0, at - before), hi = min(lines.count - 1, at + after)
        return lo <= hi ? Array(lo...hi) : []
    }

    private func fade(_ i: Int) -> Double {
        if i == index { return 1 }
        let d = Double(abs(i - at))
        return max(0.08, (i < at ? 0.5 : 0.62) - d * 0.09)
    }

    @ViewBuilder
    private func line(_ i: Int) -> some View {
        let l = lines[i]
        if l.text.isEmpty {
            if i == index { BreathingDots(color: colors.secondary, size: size * 0.4) } else { Color.clear }
        } else if i == index {
            // one Text so the line keeps a single row and shrinks to fit instead of wrapping
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            let done = words.prefix(min(sung, words.count)).map(\.text).joined()
            let rest = words.dropFirst(min(sung, words.count)).map(\.text).joined()
            (Text(done).foregroundColor(Color(rgb: colors.highlight)) + Text(rest).foregroundColor(Color(rgb: colors.text).opacity(0.42)))
                .font(LyricType.font(font, size: size))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .shadow(color: Color(rgb: colors.highlight).opacity(sung > 0 ? 0.35 : 0), radius: size * 0.3)
                .animation(.easeOut(duration: 0.18), value: sung)
        } else {
            Text(l.text)
                .font(LyricType.font(font, size: size))
                .foregroundStyle(Color(rgb: i < index ? colors.secondary : colors.text))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
    }
}
