import LytCore
import SwiftUI

/// The constellation style: every lyric line is its own small constellation over a faint, still starfield.
/// Each word is a star, placed left to right so the line still reads in order. As a word is sung its star
/// brightens, the word appears beside it and a fine line joins it to the star before. When the line changes,
/// the finished constellation drifts past and fades while the next one comes in.
/// Only opacity and transforms animate; the body redraws when a word is due.
struct ConstellationStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    var body: some View {
        GeometryReader { geo in
            ZStack {
                StarField(size: geo.size, tint: colors.secondary)
                    .equatable()
                if index >= 0, index < lines.count {
                    figure(index, in: geo.size)
                        .id(index)
                        .transition(.asymmetric(
                            insertion: .opacity.combined(with: .scale(scale: 0.9)).animation(.easeOut(duration: 0.6).delay(0.15)),
                            removal: .opacity.combined(with: .scale(scale: 1.15)).animation(.easeIn(duration: 0.45))))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    @ViewBuilder
    private func figure(_ i: Int, in size: CGSize) -> some View {
        let l = lines[i]
        if l.text.isEmpty {
            BreathingDots(color: colors.secondary, size: base * 0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            let stars = Self.layout(line: i, count: words.count, in: size, base: base)
            let lit = min(sung, words.count)
            ZStack(alignment: .topLeading) {
                // the joining lines, drawn in as each word arrives
                ForEach(1..<max(1, stars.count), id: \.self) { j in
                    Path { p in p.move(to: stars[j - 1]); p.addLine(to: stars[j]) }
                        .stroke(Color(rgb: colors.highlight).opacity(0.45), lineWidth: 1)
                        .opacity(j < lit ? 1 : 0)
                }
                ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                    star(lit: j < lit, newest: j == lit - 1)
                        .position(stars[j])
                    label(w.text, lit: j < lit, below: Self.below(j, stars))
                        .position(x: stars[j].x, y: stars[j].y + (Self.below(j, stars) ? 1 : -1) * base * 0.48)
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .animation(.easeOut(duration: 0.35), value: lit)
            .pickable(i, onPick)
        }
    }

    private func star(lit: Bool, newest: Bool) -> some View {
        let d = base * 0.16
        return ZStack {
            Circle().fill(Color(rgb: colors.highlight)).frame(width: d * 3, height: d * 3)
                .blur(radius: d * 0.9)
                .opacity(lit ? (newest ? 0.8 : 0.45) : 0)
            Circle().fill(lit ? Color.white : Color(rgb: colors.secondary)).frame(width: d, height: d)
                .opacity(lit ? 1 : 0.45)
        }
        .scaleEffect(lit ? (newest ? 1.35 : 1) : 0.7)
    }

    private func label(_ text: String, lit: Bool, below: Bool) -> some View {
        Text(text.trimmingCharacters(in: .whitespaces))
            .font(LyricType.font(font, size: base * 0.5))
            .foregroundStyle(Color(rgb: lit ? colors.text : colors.secondary))
            .fixedSize()
            .opacity(lit ? 1 : 0.22)
            .offset(y: lit ? 0 : (below ? -1 : 1) * base * 0.1)
    }

    /// Words above their star when the next star sits lower, below it when higher, so labels stay off the lines.
    static func below(_ j: Int, _ stars: [CGPoint]) -> Bool {
        let prev = j > 0 ? stars[j - 1].y : stars[j].y
        let next = j + 1 < stars.count ? stars[j + 1].y : stars[j].y
        return stars[j].y <= (prev + next) / 2
    }

    /// Where each word's star sits: spread left to right across the middle of the window, each line rising and
    /// falling in its own pattern (seeded by the line number, so a line always looks the same).
    static func layout(line: Int, count n: Int, in size: CGSize, base: CGFloat) -> [CGPoint] {
        guard n > 0 else { return [] }
        let w = min(size.width * 0.84, max(base * 2.2, base * 1.9 * CGFloat(n)))
        let left = (size.width - w) / 2
        let h = size.height * 0.42
        let seed = Double(line) * 2.39
        return (0..<n).map { j in
            let u = n == 1 ? 0.5 : CGFloat(j) / CGFloat(n - 1)
            let r = hash(line * 97 + j)
            let x = left + u * w + (r - 0.5) * (w / CGFloat(max(n, 2))) * 0.35
            let wave = sin(seed + Double(j) * 1.35) * 0.32 + (Double(r) - 0.5) * 0.36
            return CGPoint(x: x, y: size.height * 0.5 + CGFloat(wave) * h)
        }
    }

    static func hash(_ k: Int) -> CGFloat {
        let v = sin(Double(k) * 12.9898 + 78.233) * 43758.5453
        return CGFloat(v - v.rounded(.down))
    }
}

/// A faint scatter of background stars, the same every time for a given size; redrawn only when the size changes.
struct StarField: View, Equatable {
    let size: CGSize
    let tint: RGB

    var body: some View {
        Canvas { ctx, sz in
            let count = Int(sz.width * sz.height / 5200)
            for k in 0..<count {
                let x = ConstellationStyle.hash(k * 3 + 1) * sz.width
                let y = ConstellationStyle.hash(k * 3 + 2) * sz.height
                let b = ConstellationStyle.hash(k * 3 + 3)
                let d = 0.8 + b * 1.6
                ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: d, height: d)),
                         with: .color(Color(rgb: tint).opacity(0.08 + Double(b) * 0.22)))
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
    }
}
