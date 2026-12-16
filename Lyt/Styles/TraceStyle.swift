import LytCore
import SwiftUI

/// The trace style: one pen line winding through the window, with a point for every lyric line. The pen draws toward
/// the next point as the words are sung, each point lights up when its line starts, and the view glides along to
/// follow the pen. The line being sung gets a band of its own; the ones behind stay small and dim along the drawn
/// path, and the next line waits faintly at the point ahead.
///
/// It changes as the song goes. Each section draws a different route (a slow wave, joined-up loops like handwriting,
/// a sharp zigzag like a chart, or a climb up the window) with a different pen (a glowing line, a soft pencil,
/// dashes, or a hollow double line), and each line's point is its own mark: a dot, a diamond, a ring or a cross.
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

    private static func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    private var route: TraceMap.Route { TraceMap.Route(rawValue: SectionLayout.pick(lines, index: index, salt: 323, of: 4))! }

    private enum Pen: Int { case glow, pencil, dashes, double }
    private var pen: Pen { Pen(rawValue: SectionLayout.pick(lines, index: index, salt: 304, of: 4))! }

    private enum Mark: Int { case dot, diamond, ring, cross }
    private func mark(_ i: Int) -> Mark {
        let m = Self.roll(i, 1, 4)
        return Mark(rawValue: i > 0 && m == Self.roll(i - 1, 1, 4) ? (m + 1) % 4 : m)!
    }

    /// Where the pen is heading, in lines along the route, and how long it has to get there. Each time a word starts
    /// the pen sets off for the end of that word and arrives just as the next word is due, so it never waits: the
    /// last word's stroke ends on the next line's point as that line starts, and an instrumental gap is one long
    /// stroke to the next point.
    private var heading: (to: Double, over: Double) {
        guard lines.indices.contains(index) else { return (0, 0.35) }
        let l = lines[index]
        let next = index + 1 < lines.count ? lines[index + 1].t : l.t + 4
        let n = l.words.count
        if l.text.isEmpty || n == 0 {
            return (Double(index + 1), max(0.15, next - l.t))
        }
        guard sung > 0 else {
            // the line has started but its first word hasn't: on to the first word
            return (Double(index), max(0.15, l.words[0].t - l.t))
        }
        let k = min(sung, n)
        let end = k < n ? l.words[k].t : next
        return (Double(index) + Double(k) / Double(n), max(0.15, end - l.words[k - 1].t))
    }

    private var progress: Double { heading.to }

    var body: some View {
        GeometryReader { geo in
            let r = route
            let map = TraceMap(size: geo.size, base: base, route: r)
            let lo = max(0, at - behind), hi = min(lines.count - 1, at + ahead)
            let tip = map.point(at: progress)
            // follow the pen: a little left of the middle, or on a climb a little below it
            let camera = r == .climb ? CGSize(width: 0, height: geo.size.height * 0.62 - tip.y)
                                     : CGSize(width: geo.size.width * 0.4 - tip.x, height: 0)
            ZStack(alignment: .topLeading) {
                if lo <= hi {
                    // the route still to come, faint and dotted, then the drawn part
                    // past the last line the route runs on to a finish mark, so the last stroke lands somewhere
                    let end = at + ahead >= lines.count
                    TracePath(map: map, from: Double(lo), to: end ? Double(lines.count) : Double(hi))
                        .stroke(Color(rgb: colors.secondary).opacity(0.28), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, dash: [2, 7]))
                    drawn(map, from: Double(lo))
                    if end { finish(map) }
                    ForEach(lo...hi, id: \.self) { i in
                        node(i, map: map)
                        label(i, map: map, size: geo.size, camera: camera)
                    }
                    // the pen's tip
                    Circle()
                        .fill(.white)
                        .frame(width: base * 0.16, height: base * 0.16)
                        .shadow(color: Color(rgb: colors.highlight), radius: base * 0.2)
                        .position(tip)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
            .offset(camera)
            .animation(.linear(duration: heading.over), value: progress)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.12),
                                         .init(color: .black, location: 0.88), .init(color: .clear, location: 1)],
                                 startPoint: r == .climb ? .top : .leading, endPoint: r == .climb ? .bottom : .trailing))
            .id(r)
            .transition(.opacity.animation(.easeInOut(duration: 0.7)))
        }
        .clipped()
    }

    /// The part already drawn, in this section's pen.
    @ViewBuilder private func drawn(_ map: TraceMap, from: Double) -> some View {
        let path = TracePath(map: map, from: from, to: progress)
        let ink = Color(rgb: colors.highlight)
        let w = max(2.5, base * 0.05)
        switch pen {
        case .glow:
            path.stroke(ink, style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round))
                .shadow(color: ink.opacity(0.6), radius: base * 0.12)
        case .pencil:
            // three faint passes, a hair apart, like graphite
            ZStack {
                ForEach(0..<3, id: \.self) { k in
                    path.stroke(ink.opacity(0.7), style: StrokeStyle(lineWidth: w * 0.55, lineCap: .round, lineJoin: .round))
                        .offset(x: CGFloat(k - 1) * 0.8, y: CGFloat(k % 2) * 0.9 - 0.4)
                }
            }
        case .dashes:
            path.stroke(ink, style: StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round, dash: [base * 0.28, base * 0.16]))
        case .double:
            ZStack {
                path.stroke(ink, style: StrokeStyle(lineWidth: w * 2.4, lineCap: .round, lineJoin: .round))
                path.stroke(Color.black.opacity(0.75), style: StrokeStyle(lineWidth: w * 1.0, lineCap: .round, lineJoin: .round))
                    .blendMode(.destinationOut)
            }
            .compositingGroup()
        }
    }

    /// The end of the route: two short bars across it, like the finish of a surveyed line, inked when the pen arrives.
    private func finish(_ map: TraceMap) -> some View {
        let at = map.point(at: Double(lines.count))
        let before = map.point(at: Double(lines.count) - 0.04)
        let angle = atan2(at.y - before.y, at.x - before.x) + .pi / 2
        let done = progress >= Double(lines.count) - 0.001
        let ink = Color(rgb: done ? colors.highlight : colors.secondary).opacity(done ? 1 : 0.5)
        return HStack(spacing: base * 0.1) {
            Capsule().fill(ink).frame(width: 2.5, height: base * 0.5)
            Capsule().fill(ink).frame(width: 2.5, height: base * 0.5)
        }
        .rotationEffect(.radians(angle - .pi / 2))
        .shadow(color: Color(rgb: colors.highlight).opacity(done ? 0.7 : 0), radius: base * 0.15)
        .animation(.easeOut(duration: 0.5), value: done)
        .position(at)
    }

    private func node(_ i: Int, map: TraceMap) -> some View {
        let lit = i <= index
        let now = i == index
        let d = base * (now ? 0.3 : (lines[i].text.isEmpty ? 0.12 : 0.2))
        let ink = Color(rgb: lit ? colors.highlight : colors.secondary).opacity(lit ? 1 : 0.5)
        return ZStack {
            switch lines[i].text.isEmpty ? .dot : mark(i) {
            case .dot:
                Circle().stroke(ink, lineWidth: 1.5)
                Circle().fill(Color(rgb: colors.highlight)).scaleEffect(lit ? 0.62 : 0.01).opacity(lit ? 1 : 0)
            case .diamond:
                Rectangle().stroke(ink, lineWidth: 1.5).rotationEffect(.degrees(45)).scaleEffect(0.78)
                Rectangle().fill(Color(rgb: colors.highlight)).rotationEffect(.degrees(45)).scaleEffect(lit ? 0.48 : 0.01).opacity(lit ? 1 : 0)
            case .ring:
                Circle().stroke(ink, lineWidth: lit ? 3 : 1.5)
                Circle().stroke(ink.opacity(0.6), lineWidth: 1).scaleEffect(lit ? 1.5 : 0.6).opacity(lit ? 1 : 0)
            case .cross:
                Image(systemName: "plus")
                    .resizable()
                    .fontWeight(lit ? .bold : .regular)
                    .foregroundStyle(ink)
                    .rotationEffect(.degrees(lit ? 45 : 0))
            }
            if now {
                Circle().stroke(Color(rgb: colors.highlight).opacity(0.35), lineWidth: 1).scaleEffect(1.9)
            }
        }
        .frame(width: d, height: d)
        .shadow(color: Color(rgb: colors.highlight).opacity(lit ? 0.7 : 0), radius: base * 0.15)
        .animation(.spring(duration: 0.4, bounce: 0.35), value: lit)
        .position(map.point(at: Double(i)))
    }

    /// The line's words. The line being sung gets a band of its own: at the top or the bottom of the window,
    /// whichever is further from its stretch of the route (on a climb, the left or right side instead). The two
    /// before it and the one after sit small beside their points and scroll away with the route.
    @ViewBuilder
    private func label(_ i: Int, map: TraceMap, size: CGSize, camera: CGSize) -> some View {
        let l = lines[i]
        let now = i == index
        let climb = map.route == .climb
        let ref = map.point(at: Double(i) + (now ? 0.45 : 0))
        let shown = now || (i >= index - 2 && i <= index + 1)
        // a line of a word or two (a vocal "aa", a shout) is written large beside its own point rather than in the band
        let short = now && !climb && !l.text.isEmpty && l.text.count <= 14
        let place: (w: CGFloat, h: CGFloat, at: CGPoint, align: Alignment) = {
            if climb {
                // beside the route, on the side with more room
                let right = ref.x < size.width * 0.5
                let w = now ? size.width * 0.42 : size.width * 0.3
                let h = base * (now ? 3.4 : 1.1)
                let x = now ? (right ? size.width * 0.74 : size.width * 0.26) : ref.x + (right ? 1 : -1) * (w / 2 + base * 0.4)
                let y = now ? size.height * 0.5 - camera.height : ref.y
                return (w, h, CGPoint(x: x, y: y), now ? .center : (right ? .leading : .trailing))
            }
            let up = ref.y > map.size.height * 0.5
            if short {
                let p = map.point(at: Double(i))
                let h = base * 1.5
                // starting at the point and running ahead, so it stays clear of the faded edge behind the pen
                let w = size.width * 0.6
                return (w, h, CGPoint(x: p.x - base * 0.3 + w / 2, y: p.y + (up ? -1 : 1) * (base * 0.5 + h / 2)),
                        up ? .bottomLeading : .topLeading)
            }
            let w = now ? size.width * 0.8 : min(size.width * 0.4, map.step * 0.9)
            let h = base * (now ? 2.6 : 1.1)
            let gap = base * 0.35
            let x = now ? size.width * 0.5 - camera.width : ref.x
            // clear of the window's top bar and its bottom note
            let y = now ? (up ? max(map.size.height * 0.1, 52) + h / 2 : map.size.height * 0.92 - h / 2)
                        : ref.y + (up ? -(gap + h / 2) : gap + h / 2)
            return (w, h, CGPoint(x: x, y: y), now ? (up ? .top : .bottom) : (up ? .bottom : .top))
        }()
        Group {
            if l.text.isEmpty {
                // no dots after the last line: the song is over, and the finish mark says so
                if now && i < lines.count - 1 { BreathingDots(color: colors.secondary, size: base * 0.3) }
            } else if now {
                let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
                WordWrap(spacing: base * 0.2, lineSpacing: base * 0.06) {
                    ForEach(Array(words.enumerated()), id: \.offset) { j, w in
                        Text(w.text.trimmingCharacters(in: .whitespaces))
                            .font(LyricType.font(font, size: base * (short ? 1.05 : 0.68)))
                            .foregroundStyle(j < sung ? Color(rgb: colors.highlight) : Color(rgb: colors.text).opacity(0.5))
                            .animation(.easeOut(duration: 0.18), value: sung)
                    }
                }
            } else {
                Text(l.text)
                    .font(LyricType.font(font, size: base * 0.34))
                    .foregroundStyle(Color(rgb: i < index ? colors.secondary : colors.text))
                    .multilineTextAlignment(climb ? (place.align == .leading ? .leading : .trailing) : .center)
                    .lineLimit(2)
                    .opacity(i < index ? (i == index - 1 ? 0.45 : 0.25) : 0.4)
            }
        }
        .pickable(i, l.text.isEmpty ? nil : onPick)
        .frame(width: place.w, height: place.h, alignment: place.align)
        .opacity(shown ? 1 : 0)
        .position(place.at)
    }
}

/// Where each line's point sits, and the route between them. Fractional positions follow the route's curve.
struct TraceMap {
    enum Route: Int { case wave, loops, zigzag, climb }

    let size: CGSize
    let base: CGFloat
    var route: Route = .wave

    var step: CGFloat { max(base * 5.2, size.width * 0.3) }
    /// On a climb, the height between points.
    var rise: CGFloat { max(base * 3.6, size.height * 0.34) }

    private func jitter(_ k: Int) -> Double {
        let w = sin(Double(k) * 12.9898) * 43758.5453
        return (w - w.rounded(.down)) - 0.5
    }

    func node(_ k: Int) -> CGPoint {
        switch route {
        case .wave, .loops:
            // one step to the right a line, rising and falling in a slow wave, a little uneven, as if by hand
            let y = 0.5 + 0.2 * sin(Double(k) * 1.15 + 0.4) + 0.06 * jitter(k)
            return CGPoint(x: CGFloat(k) * step, y: size.height * CGFloat(y))
        case .zigzag:
            // high, low, high: a chart's peaks and troughs
            let y = 0.5 + (k % 2 == 0 ? -0.2 : 0.2) + 0.08 * jitter(k)
            return CGPoint(x: CGFloat(k) * step * 0.8, y: size.height * CGFloat(y))
        case .climb:
            let x = 0.5 + 0.2 * sin(Double(k) * 1.3 + 0.2) + 0.05 * jitter(k)
            return CGPoint(x: size.width * CGFloat(x), y: -CGFloat(k) * rise)
        }
    }

    /// A point on the route `t` lines along.
    func point(at t: Double) -> CGPoint {
        let k = Int(t.rounded(.down)), u = CGFloat(t - Double(k))
        let p1 = node(k), p2 = node(k + 1)
        if route == .zigzag {
            return CGPoint(x: p1.x + (p2.x - p1.x) * u, y: p1.y + (p2.y - p1.y) * u)
        }
        // Catmull-Rom through the points
        let p0 = node(k - 1), p3 = node(k + 2)
        func cr(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat {
            0.5 * (2 * b + (-a + c) * u + (2 * a - 5 * b + 4 * c - d) * u * u + (-a + 3 * b - 3 * c + d) * u * u * u)
        }
        var p = CGPoint(x: cr(p0.x, p1.x, p2.x, p3.x), y: cr(p0.y, p1.y, p2.y, p3.y))
        if route == .loops {
            // a joined-up loop between each pair of points: the pen runs back on itself and over, like an l
            let r = step * 0.2
            let a = 2 * CGFloat.pi * u
            let dir: CGFloat = k % 2 == 0 ? -1 : 1
            p.x += -r * sin(a)
            p.y += dir * r * (1 - cos(a)) * 0.9
        }
        return p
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
            t = min(to, t + 0.03)
            p.addLine(to: map.point(at: t))
        }
        return p
    }
}
