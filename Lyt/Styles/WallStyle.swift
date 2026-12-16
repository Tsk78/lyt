import LytCore
import SwiftUI

/// The wall style: the song as big lines of type on a surface seen at an angle. The surface slides so the line being
/// sung sits in front of you, its words marked as they're sung; lines further away recede, dim and soften, and the
/// whole thing sways slowly. Where you stand changes with the section: before a wall turned away to the right, the
/// same wall from the other side, over type painted on the ground running away from you, or in front of a flat
/// poster with every line set its own size, side and tilt. How a line is marked as it's sung changes line to line:
/// lit, run over with a marker, or underlined. Movement is transforms, opacity and blur only; the body redraws when
/// a word is due.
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
    private var row: CGFloat { size * (view == .poster ? 1.5 : (view == .ground ? 1.9 : 1.32)) }
    private var at: Int { max(index, 0) }

    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    private static func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    // MARK: - choices

    private enum View: Int { case left, right, ground, poster }
    private var view: View { View(rawValue: SectionLayout.pick(lines, index: index, salt: 212, of: 4))! }

    private enum Mark: Int { case light, marker, underline }
    /// How line `i` is marked as it's sung; never the same as the line before.
    private func mark(_ i: Int) -> Mark {
        let m = Self.roll(i, 1, 3)
        return Mark(rawValue: i > 0 && m == Self.roll(i - 1, 1, 3) ? (m + 1) % 3 : m)!
    }

    /// On the poster: each line's size, side and tilt.
    private func setting(_ i: Int) -> (scale: CGFloat, align: Alignment, tilt: Double) {
        let hook = plan.repeated.indices.contains(i) && plan.repeated[i]
        let scale: CGFloat = hook && lines[i].text.count <= 30 ? 1.1 : [0.6, 0.78, 1.0][Self.roll(i, 2, 3)]
        let align: Alignment = [.leading, .center, .trailing][Self.roll(i, 3, 3)]
        let tilt = Double(Self.roll(i, 4, 5) - 2) * 1.2
        return (scale, align, tilt)
    }

    // MARK: - body

    var body: some SwiftUI.View {
        GeometryReader { geo in
            let v = view
            let w = geo.size.width * (v == .ground ? 0.8 : 0.9)
            ZStack(alignment: .topLeading) {
                ForEach(window, id: \.self) { i in
                    let poster = setting(i)
                    // on the poster a line is fitted to the width it'll have once scaled and tilted, so it never runs off
                    line(i, view: v)
                        .frame(width: v == .poster ? w * 0.9 / max(1, poster.scale) : w, height: row,
                               alignment: v == .poster ? poster.align : (v == .right ? .trailing : (v == .ground ? .center : .leading)))
                        .frame(width: w, height: row, alignment: v == .poster ? poster.align : (v == .right ? .trailing : (v == .ground ? .center : .leading)))
                        .pickable(i, lines[i].text.isEmpty ? nil : onPick)
                        .scaleEffect(v == .poster ? poster.scale * (i == index ? 1 : 0.94) : (i == index ? 1 : 0.9),
                                     anchor: v == .poster ? UnitPoint(x: poster.align == .leading ? 0 : (poster.align == .trailing ? 1 : 0.5), y: 0.5)
                                         : (v == .right ? .trailing : (v == .ground ? .center : .leading)))
                        .rotationEffect(.degrees(v == .poster ? poster.tilt : 0))
                        .opacity(fade(i))
                        .blur(radius: CGFloat(min(abs(i - at), 4)) * size * 0.012)
                        // read top to bottom in every view: on the ground the sung lines recede up the screen and the
                        // next ones come up from under you
                        .offset(y: CGFloat(i - at) * row)
                        .transition(.opacity)
                }
            }
            .frame(width: w, height: row, alignment: .topLeading)
            .position(x: geo.size.width * 0.5, y: geo.size.height * (v == .ground ? 0.6 : 0.5))
            .animation(.spring(duration: 0.6, bounce: 0.08), value: index)
            .modifier(Stance(view: v, sway: sway, width: geo.size.width))
            .id(v)
            .transition(.opacity.animation(.easeInOut(duration: 0.8)))
        }
        .clipped()
        .onAppear {
            withAnimation(.easeInOut(duration: 11).repeatForever(autoreverses: true)) { sway = true }
        }
    }

    /// Where you stand: the turn of the wall, or the tilt of the ground, and the slow sway.
    private struct Stance: ViewModifier {
        let view: View
        let sway: Bool
        let width: CGFloat
        func body(content: Content) -> some SwiftUI.View {
            switch view {
            case .left:
                content
                    .rotation3DEffect(.degrees(sway ? 18 : 24), axis: (x: 0.18, y: 1, z: 0), anchor: .leading, perspective: 0.55)
                    .rotation3DEffect(.degrees(sway ? -2 : 2), axis: (x: 0, y: 0, z: 1))
                    .offset(x: width * 0.02)
            case .right:
                content
                    .rotation3DEffect(.degrees(sway ? -18 : -24), axis: (x: -0.18, y: 1, z: 0), anchor: .trailing, perspective: 0.55)
                    .rotation3DEffect(.degrees(sway ? 2 : -2), axis: (x: 0, y: 0, z: 1))
                    .offset(x: -width * 0.02)
            case .ground:
                content
                    // laid flat ahead of you: the sway only rocks the tilt, so the letters don't shear
                    .rotation3DEffect(.degrees(sway ? 60 : 64), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.75)
            case .poster:
                content
                    .rotation3DEffect(.degrees(sway ? 4 : -4), axis: (x: 0, y: 1, z: 0), perspective: 0.4)
            }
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

    // MARK: - a line

    @ViewBuilder
    private func line(_ i: Int, view: View) -> some SwiftUI.View {
        let l = lines[i]
        // repeated lines go up in heavy capitals, unless they're too long to read that way
        let hook = view == .poster && plan.repeated.indices.contains(i) && plan.repeated[i] && l.text.count <= 30
        if l.text.isEmpty {
            if i == index { BreathingDots(color: colors.secondary, size: size * 0.4) } else { Color.clear }
        } else if i == index {
            // one Text so the line keeps a single row and shrinks to fit instead of wrapping
            Text(sungText(i, upper: hook))
                .font(LyricType.font(font, size: size))
                .fontWeight(hook ? .heavy : nil)
                .lineLimit(1)
                .minimumScaleFactor(0.45)
                .shadow(color: Color(rgb: colors.highlight).opacity(sung > 0 && mark(i) == .light ? 0.35 : 0), radius: size * 0.3)
                .animation(.easeOut(duration: 0.18), value: sung)
        } else {
            Text(hook ? l.text.uppercased() : l.text)
                .font(LyricType.font(font, size: size))
                .fontWeight(hook ? .heavy : nil)
                .foregroundStyle(Color(rgb: i < index ? colors.secondary : colors.text))
                .lineLimit(1)
                .minimumScaleFactor(0.45)
        }
    }

    /// The line being sung: the words sung so far marked this line's way, the rest dim.
    private func sungText(_ i: Int, upper: Bool) -> AttributedString {
        let l = lines[i]
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        let n = min(sung, words.count)
        let up: (String) -> String = { upper ? $0.uppercased() : $0 }
        var done = AttributedString(up(words.prefix(n).map(\.text).joined()))
        var rest = AttributedString(up(words.dropFirst(n).map(\.text).joined()))
        let highlight = Color(rgb: colors.highlight)
        switch mark(i) {
        case .light:
            done.foregroundColor = highlight
        case .marker:
            // ink over a stroke of marker
            done.foregroundColor = Color(rgb: colors.highlight.mix(RGB(0, 0, 0), 0.82))
            done.backgroundColor = highlight.opacity(0.9)
        case .underline:
            done.foregroundColor = Color(rgb: colors.text)
            done.underlineStyle = Text.LineStyle(pattern: .solid, color: highlight)
        }
        rest.foregroundColor = Color(rgb: colors.text).opacity(0.42)
        return done + rest
    }
}
