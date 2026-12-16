import LytCore
import SwiftUI

/// The fisheye style: the lyrics seen through a lens. The line being sung is large in the middle; the lines
/// around it shrink and crowd together toward the top and bottom, the way a wide lens squeezes the edges.
/// When the next line comes, every line slides and rescales along the lens. The lens changes with the section (see
/// `Lens`). Every line is drawn at full size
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

    /// The lens this section: the barrel (lines squeezing to the top and bottom), the loupe (the barrel turned the
    /// other way up and tipped, the words round the one being sung swelling as under a magnifier), or looking up
    /// through a round lens: the line in the middle like the sky, the others standing round the rim pointing in.
    private enum Lens: Int { case barrel, loupe, up }
    private var lens: Lens { Lens(rawValue: SectionLayout.pick(lines, index: index, salt: 103, of: 3))! }

    var body: some View {
        GeometryReader { geo in
            let kind = lens
            ZStack {
                if kind == .up {
                    lookUp(geo.size).transition(.opacity.combined(with: .scale(scale: 1.15)))
                } else {
                    barrel(geo.size, flipped: kind == .loupe)
                        .rotationEffect(.degrees(kind == .loupe ? -7 : 0))
                        .transition(.opacity)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .animation(.spring(duration: 0.55, bounce: 0.1), value: index)
            .animation(.easeInOut(duration: 0.9), value: kind)
        }
    }

    private func barrel(_ s: CGSize, flipped: Bool) -> some View {
        let rows = window
        let mid = rows.firstIndex(where: { $0 >= at }) ?? 0
        return ZStack {
            ForEach(Array(rows.enumerated()), id: \.element) { k, i in
                let d = flipped ? mid - k : k - mid
                line(i, loupe: flipped)
                    .frame(width: s.width)
                    .pickable(i, lines[i].text.isEmpty ? nil : onPick)
                    .scaleEffect(Self.scale(d))
                    // tipped back along a drum: the further out, the more it curves away
                    .rotation3DEffect(.degrees(Double(max(-62, min(62, d * 11)))), axis: (x: 1, y: 0, z: 0), perspective: 0.5)
                    .opacity(Self.fade(d))
                    .offset(y: Self.place(d) * s.height)
                    .transition(.opacity)
            }
        }
    }

    /// Looking up through a round lens: the line being sung in the open middle, the lines around it standing round
    /// the rim with their tops to the middle, smaller and dimmer the further they are; the ring turns a step a line.
    private func lookUp(_ s: CGSize) -> some View {
        let R = min(s.width * 0.9, s.height * 0.86) * 0.5
        let rows = window
        let mid = rows.firstIndex(where: { $0 >= at }) ?? 0
        // three lines each side round the rim, each in its own slot of the circle
        let around = 3
        let step = 360.0 / Double(2 * around + 1)
        let r = R * 0.74
        let slot = 2 * r * CGFloat(sin(step / 2 * .pi / 180)) * 0.94
        return ZStack {
            // the sky
            RadialGradient(colors: [Color(rgb: colors.secondary).opacity(0.22), Color(rgb: colors.secondary).opacity(0.05)],
                           center: .center, startRadius: 0, endRadius: R)
                .clipShape(Circle())
                .frame(width: R * 2, height: R * 2)
            ForEach(Array(rows.enumerated()), id: \.element) { k, i in
                let d = k - mid
                if d == 0 {
                    line(i, loupe: false)
                        .frame(width: R * 1.05)
                        .scaleEffect(0.9)
                        .pickable(i, lines[i].text.isEmpty ? nil : onPick)
                } else if abs(d) <= around {
                    rim(i)
                        .frame(width: slot)
                        .opacity(max(0.2, 0.8 - 0.1 * Double(abs(d))))
                        // stood on the rim below the middle, then turned round it: tops point in
                        .offset(y: r)
                        .rotationEffect(.degrees(Double(d) * step))
                        .transition(.opacity)
                }
            }
            // the lens: dark outside the circle, a heavy rim, a thin coloured fringe
            Rectangle().fill(Color.black.opacity(0.82))
                .mask(Rectangle().overlay(Circle().frame(width: R * 2, height: R * 2).blendMode(.destinationOut)).compositingGroup())
                .allowsHitTesting(false)
            Circle().strokeBorder(
                AngularGradient(colors: [Color(white: 0.05), Color(white: 0.28), Color(white: 0.05), Color(white: 0.2), Color(white: 0.05)], center: .center),
                lineWidth: R * 0.05)
                .frame(width: R * 2.04, height: R * 2.04)
            Circle().stroke(Color(red: 0.4, green: 0.55, blue: 1).opacity(0.35), lineWidth: 2)
                .frame(width: R * 1.93, height: R * 1.93)
                .blur(radius: 1)
            Circle().stroke(Color(red: 1, green: 0.7, blue: 0.3).opacity(0.18), lineWidth: 2)
                .frame(width: R * 1.9, height: R * 1.9)
                .blur(radius: 1.5)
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
    private func line(_ i: Int, loupe: Bool) -> some View {
        let l = lines[i]
        if l.text.isEmpty {
            if i == index { BreathingDots(color: colors.secondary, size: base * 0.4) } else { Color.clear.frame(height: 1) }
        } else {
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            let current = i == index
            WordWrap(spacing: base * 0.26, lineSpacing: base * 0.08) {
                ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                    Text(w.text.trimmingCharacters(in: .whitespaces))
                        .font(LyricType.font(font, size: base * (current && loupe ? swell(j) : 1)))
                        .foregroundStyle(color(current: current, lit: j < sung))
                        .animation(current ? .easeOut(duration: 0.18) : nil, value: sung)
                }
            }
        }
    }

    /// A line on the rim: one row, shrunk to fit its slot.
    private func rim(_ i: Int) -> some View {
        Text(lines[i].text.isEmpty ? "· · ·" : lines[i].text)
            .font(LyricType.font(font, size: base * 0.5))
            .foregroundStyle(Color(rgb: colors.secondary))
            .multilineTextAlignment(.center)
            .lineLimit(2)
            .minimumScaleFactor(0.4)
            .pickable(i, nil)
    }

    /// Under the loupe: the word being sung largest, its neighbours a little, the rest as they are.
    private func swell(_ j: Int) -> CGFloat {
        let x = Double(j) - Double(max(0, sung - 1))
        return 1 + 0.5 * exp(-x * x / 1.1)
    }

    private func color(current: Bool, lit: Bool) -> Color {
        guard current else { return Color(rgb: colors.secondary) }
        return lit ? Color(rgb: colors.highlight) : Color(rgb: colors.text).opacity(0.45)
    }
}
