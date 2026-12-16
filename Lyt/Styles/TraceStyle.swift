import LytCore
import SwiftUI

/// The trace style: one smooth pen line winding across the window, with a point for every lyric line.
/// The pen draws toward the next point as the words are sung, each point lights up when its line starts,
/// and the view glides along to follow the pen. The line being sung sits beside its point; the ones behind
/// stay small and dim along the drawn path, and the next line waits faintly at the point ahead.
/// It redraws when a word is due; between words only the pen's end and the view's position animate.
struct TraceStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    private let behind = 5, ahead = 4
    private var at: Int { max(index, 0) }

    /// How far the pen has got, in lines: the current line's number plus how much of it has been sung
    /// (stopping a little short of the next point, which is reached when the next line starts).
    private var progress: Double {
        guard index >= 0, index < lines.count else { return 0 }
        let words = lines[index].words.count
        let part = words == 0 ? (lines[index].text.isEmpty ? 0.5 : 0) : Double(min(sung, words)) / Double(words)
        return Double(index) + part * 0.88
    }

    var body: some View {
        GeometryReader { geo in
            let map = TraceMap(size: geo.size, base: base)
            let lo = max(0, at - behind), hi = min(lines.count - 1, at + ahead)
            let pen = map.point(at: progress)
            let camera = geo.size.width * 0.4 - pen.x
            ZStack(alignment: .topLeading) {
                if lo <= hi {
                    // the route still to come, faint and dotted, then the drawn part
                    TracePath(map: map, from: Double(lo), to: Double(hi))
                        .stroke(Color(rgb: colors.secondary).opacity(0.28), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 7]))
                    TracePath(map: map, from: Double(lo), to: progress)
                        .stroke(Color(rgb: colors.highlight), style: StrokeStyle(lineWidth: max(2.5, base * 0.05), lineCap: .round, lineJoin: .round))
                        .shadow(color: Color(rgb: colors.highlight).opacity(0.6), radius: base * 0.12)

                    ForEach(lo...hi, id: \.self) { i in
                        node(i, map: map)
                        label(i, map: map, width: geo.size.width, camera: camera)
                    }
                    // the pen's tip
                    Circle()
                        .fill(.white)
                        .frame(width: base * 0.16, height: base * 0.16)
                        .shadow(color: Color(rgb: colors.highlight), radius: base * 0.2)
                        .position(pen)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            // follow the pen: keep it a little left of the middle
            .offset(x: camera)
            .animation(.easeInOut(duration: 0.35), value: progress)
        }
        .clipped()
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                     .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                             startPoint: .leading, endPoint: .trailing))
    }

    private func node(_ i: Int, map: TraceMap) -> some View {
        let lit = i <= index
        let now = i == index
        let d = base * (now ? 0.3 : (lines[i].text.isEmpty ? 0.12 : 0.2))
        return ZStack {
            Circle().stroke(Color(rgb: lit ? colors.highlight : colors.secondary).opacity(lit ? 1 : 0.5), lineWidth: 1.5)
            Circle().fill(Color(rgb: colors.highlight)).scaleEffect(lit ? 0.62 : 0.01).opacity(lit ? 1 : 0)
            if now {
                Circle().stroke(Color(rgb: colors.highlight).opacity(0.35), lineWidth: 1).scaleEffect(1.9)
            }
        }
        .frame(width: d, height: d)
        .shadow(color: Color(rgb: colors.highlight).opacity(lit ? 0.7 : 0), radius: base * 0.15)
        .animation(.spring(duration: 0.4, bounce: 0.35), value: lit)
        .position(map.point(at: Double(i)))
    }

    /// The line's words. The line being sung gets a band of its own, at the top or the bottom of the window,
    /// whichever is further from its stretch of the route. The two before it and the one after sit small beside
    /// their points (above when the route runs low, below when it runs high) and scroll away with the route.
    @ViewBuilder
    private func label(_ i: Int, map: TraceMap, width: CGFloat, camera: CGFloat) -> some View {
        let l = lines[i]
        let now = i == index
        let ref = map.point(at: Double(i) + (now ? 0.45 : 0))
        let up = ref.y > map.size.height * 0.5
        let boxW = now ? width * 0.8 : min(width * 0.4, map.step * 0.9)
        let boxH = base * (now ? 2.6 : 1.1)
        let gap = base * 0.35
        let x = now ? width * 0.5 - camera : ref.x
        // clear of the window's top bar and its bottom note
        let y = now ? (up ? max(map.size.height * 0.1, 52) + boxH / 2 : map.size.height * 0.92 - boxH / 2)
                    : ref.y + (up ? -(gap + boxH / 2) : gap + boxH / 2)
        let shown = now || (i >= index - 2 && i <= index + 1)
        Group {
            if l.text.isEmpty {
                if now { BreathingDots(color: colors.secondary, size: base * 0.3) }
            } else if now {
                let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
                WordWrap(spacing: base * 0.2, lineSpacing: base * 0.06) {
                    ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                        Text(w.text.trimmingCharacters(in: .whitespaces))
                            .font(LyricType.font(font, size: base * 0.68))
                            .foregroundStyle(j < sung ? Color(rgb: colors.highlight) : Color(rgb: colors.text).opacity(0.5))
                            .animation(.easeOut(duration: 0.18), value: sung)
                    }
                }
            } else {
                Text(l.text)
                    .font(LyricType.font(font, size: base * 0.34))
                    .foregroundStyle(Color(rgb: i < index ? colors.secondary : colors.text))
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .opacity(i < index ? (i == index - 1 ? 0.45 : 0.25) : 0.4)
            }
        }
        .pickable(i, l.text.isEmpty ? nil : onPick)
        .frame(width: boxW, height: boxH, alignment: now ? (up ? .top : .bottom) : (up ? .bottom : .top))
        .opacity(shown ? 1 : 0)
        .position(x: x, y: y)
    }
}

/// Where each line's point sits: one step to the right per line, rising and falling in a slow wave
/// with a little unevenness, so the route looks drawn by hand. Fractional positions follow a smooth curve.
struct TraceMap {
    let size: CGSize
    let base: CGFloat
    var step: CGFloat { max(base * 5.2, size.width * 0.3) }

    func node(_ k: Int) -> CGPoint {
        let wobble = sin(Double(k) * 12.9898) * 43758.5453
        let jitter = (wobble - wobble.rounded(.down)) - 0.5
        let y = 0.5 + 0.2 * sin(Double(k) * 1.15 + 0.4) + 0.06 * jitter
        return CGPoint(x: CGFloat(k) * step, y: size.height * CGFloat(y))
    }

    /// A point on the route `t` lines along (Catmull-Rom through the points).
    func point(at t: Double) -> CGPoint {
        let k = Int(t.rounded(.down)), u = CGFloat(t - Double(k))
        let p0 = node(k - 1), p1 = node(k), p2 = node(k + 1), p3 = node(k + 2)
        func cr(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            0.5 * (2 * b + (-a + c) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (-a + 3 * b - 3 * c + d) * u * u * u)
        }
        return CGPoint(x: cr(p0.x, p1.x, p2.x, p3.x), y: cr(p0.y, p1.y, p2.y, p3.y))
    }
}

/// The route between two positions, in short pieces; its end animates with `to`.
struct TracePath: Shape {
    let map: TraceMap
    let from: Double
    var to: Double

    var animatableData: Double {
        get { to }
        set { to = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var p = Path()
        guard to > from else { return p }
        p.move(to: map.point(at: from))
        var t = from
        while t < to {
            t = min(to, t + 0.05)
            p.addLine(to: map.point(at: t))
        }
        return p
    }
}
