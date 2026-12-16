import LytCore
import SwiftUI

/// The constellation style: every lyric line is its own small constellation over a faint, still starfield.
/// Each word is a star, placed so the line still reads in order. As a word is sung its star brightens, the word
/// appears beside it and a fine line joins it to the star before.
///
/// The sky changes with the section: the stars run left to right in a wave, bow across the sky in an arc, wander like
/// a real constellation's figure, or sit on an old star chart with its grid, border and catalogue label. Each line
/// joins its stars its own way (solid, dashed or dotted) and leaves its own way: drifting past, the sky turning, or
/// flying through as the next comes in. Only opacity and transforms animate; the body redraws when a word is due.
struct ConstellationStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    enum Sky: Int { case line, arc, walk, chart }
    private var sky: Sky { Sky(rawValue: SectionLayout.pick(lines, index: index, salt: 411, of: 4))! }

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

    var body: some View {
        GeometryReader { geo in
            let k = sky
            ZStack {
                StarField(size: geo.size, tint: colors.secondary)
                    .equatable()
                if k == .chart {
                    ChartGrid(size: geo.size, tint: colors.secondary)
                        .transition(.opacity.animation(.easeInOut(duration: 1)))
                }
                if index >= 0, index < lines.count {
                    figure(index, sky: k, in: geo.size)
                        .id(index)
                        .transition(leaving(index))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
    }

    /// How line `i` comes in and goes: drifting past, the sky turning, or flying through.
    private func leaving(_ i: Int) -> AnyTransition {
        switch Self.roll(i, 1, 3) {
        case 0:
            .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.9)).animation(.easeOut(duration: 0.6).delay(0.15)),
                        removal: .opacity.combined(with: .scale(scale: 1.15)).animation(.easeIn(duration: 0.45)))
        case 1:
            .asymmetric(insertion: .opacity.combined(with: .modifier(active: Turn(degrees: -14), identity: Turn(degrees: 0)))
                            .animation(.easeOut(duration: 0.9)),
                        removal: .opacity.combined(with: .modifier(active: Turn(degrees: 14), identity: Turn(degrees: 0)))
                            .animation(.easeIn(duration: 0.7)))
        default:
            .asymmetric(insertion: .opacity.combined(with: .scale(scale: 0.45)).animation(.easeOut(duration: 0.7).delay(0.1)),
                        removal: .opacity.combined(with: .scale(scale: 2.2)).animation(.easeIn(duration: 0.5)))
        }
    }

    @ViewBuilder
    private func figure(_ i: Int, sky: Sky, in size: CGSize) -> some View {
        let l = lines[i]
        if l.text.isEmpty {
            BreathingDots(color: colors.secondary, size: base * 0.3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
            let stars = Self.layout(line: i, count: words.count, in: size, base: base, sky: sky)
            let lit = min(sung, words.count)
            let dash: [CGFloat] = [[], [base * 0.12, base * 0.09], [1, base * 0.1]][Self.roll(i, 2, 3)]
            ZStack(alignment: .topLeading) {
                // the joining lines, drawn in as each word arrives
                ForEach(1..<max(1, stars.count), id: \.self) { j in
                    Path { p in p.move(to: stars[j - 1]); p.addLine(to: stars[j]) }
                        .stroke(Color(rgb: colors.highlight).opacity(0.5), style: StrokeStyle(lineWidth: 1, lineCap: .round, dash: dash))
                        .opacity(j < lit ? 1 : 0)
                }
                ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                    star(lit: j < lit, newest: j == lit - 1)
                        .position(stars[j])
                    label(w.text, lit: j < lit, below: Self.below(j, stars))
                        .position(x: stars[j].x, y: stars[j].y + (Self.below(j, stars) ? 1 : -1) * base * 0.48)
                }
                if sky == .chart, let low = stars.max(by: { $0.y < $1.y }) {
                    catalogue(i)
                        .position(x: stars.map(\.x).reduce(0, +) / CGFloat(stars.count), y: min(size.height * 0.9, low.y + base * 1.3))
                }
            }
            .frame(width: size.width, height: size.height, alignment: .topLeading)
            .animation(.easeOut(duration: 0.35), value: lit)
            .pickable(i, onPick)
        }
    }

    /// The chart's label under a figure: its catalogue number and what it is.
    private func catalogue(_ i: Int) -> some View {
        let hook = plan.repeated.indices.contains(i) && plan.repeated[i]
        let n = lines[..<i].filter { !$0.text.isEmpty }.count + 1
        return Text("\(hook ? "HOOK" : "VERSE") · No. \(n)")
            .font(.system(size: base * 0.26, weight: .medium, design: .serif))
            .tracking(base * 0.06)
            .foregroundStyle(Color(rgb: colors.secondary).opacity(0.7))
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

    /// Where each word's star sits, seeded by the line number so a line always looks the same in a given sky.
    static func layout(line: Int, count n: Int, in size: CGSize, base: CGFloat, sky: Sky = .line) -> [CGPoint] {
        guard n > 0 else { return [] }
        let w = min(size.width * 0.84, max(base * 2.2, base * 1.9 * CGFloat(n)))
        let left = (size.width - w) / 2
        let h = size.height * 0.42
        switch sky {
        case .line:
            // left to right across the middle, rising and falling in the line's own pattern
            let seed = Double(line) * 2.39
            return (0..<n).map { j in
                let u = n == 1 ? 0.5 : CGFloat(j) / CGFloat(n - 1)
                let r = hash(line * 97 + j)
                let x = left + u * w + (r - 0.5) * (w / CGFloat(max(n, 2))) * 0.35
                let wave = sin(seed + Double(j) * 1.35) * 0.32 + (Double(r) - 0.5) * 0.36
                return CGPoint(x: x, y: size.height * 0.5 + CGFloat(wave) * h)
            }
        case .arc:
            // bowed across the sky, up and over
            let rx = w / 2, ry = size.height * 0.3
            let c = CGPoint(x: size.width / 2, y: size.height * 0.66)
            return (0..<n).map { j in
                let u = n == 1 ? 0.5 : Double(j) / Double(n - 1)
                let a = Double.pi * (0.92 - 0.84 * u)
                let r = Double(hash(line * 71 + j)) - 0.5
                return CGPoint(x: c.x + rx * CGFloat(cos(a)), y: c.y - ry * CGFloat(sin(a) + r * 0.18))
            }
        case .walk, .chart:
            // a wandering figure: each star a step on from the last, turning a little each time, then centred
            let stepLen = min(w / CGFloat(max(1, n - 1)) * 1.15, base * 2.6)
            var heading = (Double(hash(line * 13)) - 0.5) * 1.2
            var p = CGPoint.zero
            var pts: [CGPoint] = [p]
            for j in 1..<max(1, n) {
                heading += (Double(hash(line * 31 + j)) - 0.5) * 1.9
                heading = max(-1.25, min(1.25, heading))
                p = CGPoint(x: p.x + stepLen * CGFloat(cos(heading)), y: p.y + stepLen * CGFloat(sin(heading)))
                pts.append(p)
            }
            let minX = pts.map(\.x).min()!, maxX = pts.map(\.x).max()!
            let minY = pts.map(\.y).min()!, maxY = pts.map(\.y).max()!
            // fit it to the middle of the window, squashing it if it's too tall
            let fit = min(1, size.height * 0.56 / max(1, maxY - minY), size.width * 0.84 / max(1, maxX - minX))
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            return pts.map { CGPoint(x: size.width / 2 + ($0.x - cx) * fit, y: size.height * 0.48 + ($0.y - cy) * fit) }
        }
    }

    static func hash(_ k: Int) -> CGFloat {
        let v = sin(Double(k) * 12.9898 + 78.233) * 43758.5453
        return CGFloat(v - v.rounded(.down))
    }
}

/// The sky turning about the middle, for a line coming in or leaving.
private struct Turn: ViewModifier {
    let degrees: Double
    func body(content: Content) -> some View {
        content.rotationEffect(.degrees(degrees), anchor: UnitPoint(x: 0.5, y: 1.4))
    }
}

/// An old star chart's lines: curved circles of declination and the hour lines meeting far below, and a dashed
/// border, all faint.
private struct ChartGrid: View {
    let size: CGSize
    let tint: RGB

    var body: some View {
        Canvas { c, s in
            let ink = Color(rgb: tint)
            let pole = CGPoint(x: s.width / 2, y: s.height * 2.1)
            for k in 0..<7 {
                let r = s.height * (1.35 + CGFloat(k) * 0.16)
                c.stroke(Path(ellipseIn: CGRect(x: pole.x - r, y: pole.y - r, width: 2 * r, height: 2 * r)),
                         with: .color(ink.opacity(0.12)), lineWidth: 0.7)
            }
            for k in -5...5 {
                let a = -Double.pi / 2 + Double(k) * 0.09
                var p = Path()
                p.move(to: pole)
                p.addLine(to: CGPoint(x: pole.x + CGFloat(cos(a)) * s.height * 3, y: pole.y + CGFloat(sin(a)) * s.height * 3))
                c.stroke(p, with: .color(ink.opacity(0.1)), lineWidth: 0.7)
            }
            let border = CGRect(x: s.width * 0.08, y: s.height * 0.1, width: s.width * 0.84, height: s.height * 0.82)
            c.stroke(Path(border), with: .color(ink.opacity(0.22)), style: StrokeStyle(lineWidth: 0.8, dash: [6, 5]))
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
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
