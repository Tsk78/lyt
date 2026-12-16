import LytCore
import SwiftUI

/// The fisheye style: the lyrics seen through a lens. The line being sung is large in the middle; the lines
/// around it shrink and crowd together toward the top and bottom, the way a wide lens squeezes the edges.
/// When the next line comes, every line slides and rescales along the lens. Every line is drawn at full size
/// and only scaled and moved, so the change is transforms and opacity; the body redraws when a word is due.
struct FisheyeStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// Lines kept either side of the current one; past this the lens has squeezed them to nothing.
    private let reach = 7
    private var at: Int { max(index, 0) }

    var body: some View {
        GeometryReader { geo in
            ZStack {
                let rows = window
                let mid = rows.firstIndex(where: { $0 >= at }) ?? 0
                ForEach(Array(rows.enumerated()), id: \.element) { k, i in
                    let d = k - mid
                    line(i)
                        .frame(width: geo.size.width)
                        .pickable(i, lines[i].text.isEmpty ? nil : onPick)
                        .scaleEffect(Self.scale(d))
                        // tipped back along a drum: the further out, the more it curves away
                        .rotation3DEffect(.degrees(Double(max(-62, min(62, d * 11)))), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                        .opacity(Self.fade(d))
                        .offset(y: Self.place(d) * geo.size.height)
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(duration: 0.55, bounce: 0.1), value: index)
        }
    }

    /// The sung lines around the current one, `reach` either side; a gap only shows while it's the current line.
    private var window: [Int] {
        guard !lines.isEmpty else { return [] }
        let real = { (i: Int) in !lines[i].text.isEmpty || i == index }
        let before = (0..<min(at, lines.count)).reversed().filter(real).prefix(reach).reversed()
        let after = (min(at, lines.count - 1)..<lines.count).filter(real).prefix(reach + 1)
        return Array(before) + Array(after)
    }

    /// Where a line `d` away from the current one sits, as a share of the height from the middle:
    /// a clear gap around the current line, then closer and closer together toward the edges.
    static func place(_ d: Int) -> CGFloat {
        guard d != 0 else { return 0 }
        let a = CGFloat(abs(d))
        let y = 0.085 + 0.39 * tanh((a - 0.5) * 0.48)
        return d < 0 ? -y : y
    }

    static func scale(_ d: Int) -> CGFloat {
        d == 0 ? 1 : 0.6 * exp(-0.36 * CGFloat(abs(d) - 1))
    }

    static func fade(_ d: Int) -> Double {
        d == 0 ? 1 : max(0, 0.72 * exp(-0.3 * Double(abs(d) - 1)) - (abs(d) >= 7 ? 0.2 : 0))
    }

    @ViewBuilder
    private func line(_ i: Int) -> some View {
        let l = lines[i]
        if l.text.isEmpty {
            if i == index { BreathingDots(color: colors.secondary, size: base * 0.4) } else { Color.clear.frame(height: 1) }
        } else {
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            let current = i == index
            WordWrap(spacing: base * 0.26, lineSpacing: base * 0.08) {
                ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                    Text(w.text.trimmingCharacters(in: .whitespaces))
                        .font(LyricType.font(font, size: base))
                        .foregroundStyle(color(current: current, lit: j < sung))
                        .animation(current ? .easeOut(duration: 0.18) : nil, value: sung)
                }
            }
        }
    }

    private func color(current: Bool, lit: Bool) -> Color {
        guard current else { return Color(rgb: colors.secondary) }
        return lit ? Color(rgb: colors.highlight) : Color(rgb: colors.text).opacity(0.45)
    }
}
