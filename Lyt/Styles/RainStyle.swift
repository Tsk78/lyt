import CoreText
import LytCore
import SwiftUI

/// The rain style: a fogged window at dusk, rain beading and running down it, warm light and the shapes of buildings
/// soft behind. Each line is written into the fog by a fingertip, letter by letter and stroke by stroke, at the pace
/// it's sung: where the finger passes the glass clears and the view shows through sharp. The trail isn't clean: the
/// finger presses harder where it starts, water gathers along the edges in beads, and after a while drops run down
/// from the bottoms of the letters. No two lines go the same way: each lands somewhere new at its own slant, written
/// quick and light, steady, or slowly after a breath fogs the patch first; and the line before leaves its own way,
/// the fog creeping back over it, a splash of water washing it off and clearing the glass, or a hand wiping it off.
///
/// The strokes come from a handwriting face on the Mac, thinned to centre lines on first use (`StrokeTracer`).
struct RainStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    /// When the last word or line was heard, and its time in the song: the clock runs on from there.
    @State private var heard = (at: Date(), t: 0.0)
    /// The last splash of water to hit the glass, if one is still running down it.
    @State private var splash: Splash? = nil
    /// Which view is outside: each splash washes the glass and it's somewhere else when it clears.
    @State private var scene = 0

    /// Points per em of the handwriting.
    private var em: CGFloat { base * 2.1 }

    var body: some View {
        GeometryReader { geo in
            let s = geo.size
            let clock: (Date) -> Double = { [heard] d in heard.t + d.timeIntervalSince(heard.at) }
            ZStack {
                view(sharp: false, in: s)
                    .blur(radius: 28)
                    .id(scene)
                    .transition(.opacity)
                Color(red: 0.93, green: 0.9, blue: 0.86).opacity(0.2)
                breath(in: s)
                // the view through the cleared glass
                // cleared glass reads darker than the fog, which scatters the light
                view(sharp: true, in: s)
                    .id(scene)
                    .transition(.opacity)
                    .overlay(Color.black.opacity(0.38))
                    .mask(ZStack {
                        writing(in: s, clock: clock, layer: .clear)
                        SplashLayer(splash: splash, layer: .clear)
                    })
                writing(in: s, clock: clock, layer: .water)
                SplashLayer(splash: splash, layer: .water)
                TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
                    Canvas { c, size in rain(c, size, t: ctx.date.timeIntervalSinceReferenceDate) }
                }
                .allowsHitTesting(false)
            }
            .frame(width: s.width, height: s.height)
        }
        .padding(-48)
        .onAppear { mark() }
        .onChange(of: sung) { mark() }
        .onChange(of: index) { old, _ in
            mark()
            // a line that leaves in a splash: the water hits near it as it goes
            if lines.indices.contains(old), !lines[old].text.isEmpty, leave(old) == .splash {
                let at = spot(old)
                let p = CGPoint(x: at.x + (CGFloat(roll(old, 5, 100)) / 100 - 0.5) * 0.16, y: at.y - 0.06)
                splash = Splash(at: Date(), point: p, seed: old)
                // while the water's on the glass, the view outside changes
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    withAnimation(.easeInOut(duration: 1.8)) { scene += 1 }
                }
            }
        }
    }

    private func mark() {
        guard lines.indices.contains(index) else { return }
        let l = lines[index]
        let t = sung > 0 && sung <= l.words.count ? l.words[sung - 1].t : l.t
        heard = (Date(), t)
    }

    // MARK: - choices

    private func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    /// How a line is written: quick and light, steady, or slow after a breath.
    private enum Hand: Int { case light, steady, breath }
    private enum Leave: Int { case fog, splash, wipe }

    private func hand(_ i: Int) -> Hand { Hand(rawValue: roll(i, 1, 3))! }
    private func leave(_ i: Int) -> Leave { Leave(rawValue: roll(i, 2, 3))! }

    private static let spots: [CGPoint] = [.init(x: 0.4, y: 0.38), .init(x: 0.6, y: 0.42), .init(x: 0.42, y: 0.6),
                                           .init(x: 0.58, y: 0.66), .init(x: 0.5, y: 0.5), .init(x: 0.4, y: 0.72)]

    /// Where line `i` is written: never where the one before it was.
    private func spot(_ i: Int) -> CGPoint {
        var k = roll(i, 3, Self.spots.count)
        if i > 0, k == roll(i - 1, 3, Self.spots.count) { k = (k + 1) % Self.spots.count }
        return Self.spots[k]
    }

    private func tilt(_ i: Int) -> Double { Double(roll(i, 4, 9) - 4) * 0.9 }

    // MARK: - the writing

    private var singing: Bool { lines.indices.contains(index) && !lines[index].text.isEmpty }

    private func writing(in s: CGSize, clock: @escaping (Date) -> Double, layer: FingerLine.Layer) -> some View {
        ZStack {
            if singing {
                let i = index
                let h = hand(i)
                FingerLine(layout: FogHand.layout(lines[i].text, maxWidth: s.width * 0.7 / em),
                           timing: timing(i, slow: h == .breath), em: em,
                           pen: [0.072, 0.088, 0.1][h.rawValue], clock: clock, layer: layer, seed: i)
                    .rotationEffect(.degrees(tilt(i)))
                    .position(x: spot(i).x * s.width, y: spot(i).y * s.height)
                    .pickable(i, layer == .water ? onPick : nil)
                    .id(i)
                    .transition(.asymmetric(insertion: .identity, removal: removal(i)))
            }
        }
        .animation(.easeOut(duration: 1.8), value: index)
    }

    /// When each word's writing starts and how long it takes: it starts as the word is sung and takes about as long
    /// as the word lasts, a little longer for a slow hand.
    private func timing(_ i: Int, slow: Bool) -> [(t: Double, d: Double)] {
        let l = lines[i]
        let end = i + 1 < lines.count ? lines[i + 1].t : l.t + 4
        let words = l.words.isEmpty ? [LyricWord(t: l.t, text: l.text)] : l.words
        return words.enumerated().map { j, w in
            let next = j + 1 < words.count ? words[j + 1].t : end
            let letters = Double(w.text.count)
            let d = max(0.3, min(letters * (slow ? 0.16 : 0.11), (next - w.t) * 0.95))
            return (w.t, d)
        }
    }

    private func removal(_ i: Int) -> AnyTransition {
        switch leave(i) {
        case .fog: .modifier(active: FogBack(amount: 1), identity: FogBack(amount: 0))
        case .splash: AnyTransition.modifier(active: Washed(amount: 1), identity: Washed(amount: 0)).animation(.easeIn(duration: 0.4))
        case .wipe: .modifier(active: WipeOff(amount: 1), identity: WipeOff(amount: 0))
        }
    }

    /// Before a slow line, a breath fogs the patch where it'll be written.
    @ViewBuilder private func breath(in s: CGSize) -> some View {
        if singing, hand(index) == .breath {
            Ellipse()
                .fill(Color.white.opacity(0.14))
                .frame(width: s.width * 0.52, height: s.height * 0.3)
                .blur(radius: s.width * 0.05)
                .position(x: spot(index).x * s.width, y: spot(index).y * s.height)
                .transition(.opacity.animation(.easeOut(duration: 2.5)))
        }
    }

    // MARK: - outside

    /// The view through the window, one of four and changing with each splash: dusk over a city, a street at night,
    /// woods, or a harbour. Sharp where the glass is clear; the fogged glass shows it blurred. Lit in the cover's colours.
    /// Photos for the view (in RainViews, from Unsplash), loaded once.
    @MainActor private static let photos: [NSImage] = {
        ["fog-street", "wet-alley", "city-dusk", "forest", "harbour", "mountain-lake", "bridge", "train"].compactMap {
            Bundle.main.url(forResource: $0, withExtension: "jpg", subdirectory: "RainViews").flatMap(NSImage.init(contentsOf:))
        }
    }()

    /// The view through the window: a photo, a different one after each splash (each song starts on its own), or the
    /// drawn scenes if the photos aren't there.
    @ViewBuilder private func view(sharp: Bool, in s: CGSize) -> some View {
        let photos = Self.photos
        if photos.isEmpty {
            drawn(in: s)
        } else {
            Image(nsImage: photos[(scene + lines.count) % photos.count])
                .resizable()
                .scaledToFill()
                .frame(width: s.width, height: s.height)
                .clipped()
                // dusk: a little darker, so the fog and the writing read over it
                .overlay(Color.black.opacity(0.18))
        }
    }

    private func drawn(in s: CGSize) -> some View {
        let glow = Color(rgb: colors.highlight)
        let sky = Color(rgb: colors.secondary)
        let k = scene % 4
        return Canvas { c, s in
            switch k {
            case 0: dusk(c, s, glow: glow, sky: sky)
            case 1: street(c, s, glow: glow, sky: sky)
            case 2: woods(c, s, glow: glow, sky: sky)
            default: harbour(c, s, glow: glow, sky: sky)
            }
        }
    }

    private func fill(_ c: GraphicsContext, _ s: CGSize, _ top: Color, _ bottom: Color) {
        c.fill(Path(CGRect(origin: .zero, size: s)),
               with: .linearGradient(Gradient(colors: [top, bottom]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s.height)))
    }

    /// A soft round light, the way a lamp looks through wet glass.
    private func lamp(_ c: GraphicsContext, _ p: CGPoint, r: CGFloat, _ color: Color, _ alpha: Double = 1) {
        c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
               with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9 * alpha), color.opacity(0.8 * alpha), color.opacity(0)]),
                                     center: p, startRadius: 0, endRadius: r))
    }

    /// Dusk: a warm glow low on one side, the dark shapes of buildings and their lit windows.
    private func dusk(_ c: GraphicsContext, _ s: CGSize, glow: Color, sky: Color) {
        fill(c, s, sky.opacity(0.55), Color(white: 0.06))
        let sun = CGPoint(x: s.width * 0.18, y: s.height * 0.62)
        c.fill(Path(CGRect(origin: .zero, size: s)),
               with: .radialGradient(Gradient(colors: [Color.white.opacity(0.9), glow.opacity(0.85), glow.opacity(0)]),
                                     center: sun, startRadius: 0, endRadius: s.width * 0.55))
        // buildings, darker towards the right
        var x: CGFloat = -10
        var k = 0
        while x < s.width {
            let bw = s.width * (0.06 + CGFloat(roll(k, 60, 8)) / 100)
            let bh = s.height * (0.25 + CGFloat(roll(k, 61, 45)) / 100)
            let rect = CGRect(x: x, y: s.height - bh, width: bw, height: bh)
            let shade = 0.1 + 0.25 * Double(1 - min(1, abs(rect.midX - sun.x) / s.width * 1.6))
            c.fill(Path(rect), with: .color(Color(white: 0.05).opacity(0.75 - shade)))
            // a few lit windows
            for n in 0..<14 where roll(k * 31 + n, 62, 3) == 0 {
                let wx = rect.minX + CGFloat(roll(k * 31 + n, 63, 100)) / 100 * (bw - 6)
                let wy = rect.minY + 10 + CGFloat(roll(k * 31 + n, 64, 100)) / 100 * (bh - 20)
                c.fill(Path(CGRect(x: wx, y: wy, width: 3, height: 4)), with: .color(Color(red: 1, green: 0.85, blue: 0.6).opacity(0.85)))
            }
            x += bw + s.width * 0.008
            k += 1
        }
    }

    /// A street at night: lamps running off to a point, car lights, a shop sign, all doubled in the wet road.
    private func street(_ c: GraphicsContext, _ s: CGSize, glow: Color, sky: Color) {
        fill(c, s, Color(red: 0.05, green: 0.07, blue: 0.13), Color(white: 0.03))
        let vanish = CGPoint(x: s.width * 0.56, y: s.height * 0.5)
        // the buildings each side, as dark walls closing in
        for side in [-1.0, 1.0] {
            var wall = Path()
            let edge = side < 0 ? 0 : s.width
            wall.move(to: CGPoint(x: edge, y: 0))
            wall.addLine(to: CGPoint(x: vanish.x + CGFloat(side) * s.width * 0.05, y: vanish.y - s.height * 0.12))
            wall.addLine(to: CGPoint(x: vanish.x + CGFloat(side) * s.width * 0.05, y: vanish.y + s.height * 0.02))
            wall.addLine(to: CGPoint(x: edge, y: s.height * 0.82))
            wall.closeSubpath()
            c.fill(wall, with: .color(Color(white: 0.02).opacity(0.8)))
        }
        let warm = Color(red: 1, green: 0.72, blue: 0.4)
        // lamps both sides, smaller towards the vanishing point, each with a streak of reflection below
        for k in 0..<7 {
            let d = pow(0.7, CGFloat(k))
            for side in [-1.0, 1.0] {
                let p = CGPoint(x: vanish.x + CGFloat(side) * s.width * 0.46 * d, y: vanish.y - s.height * 0.36 * d)
                lamp(c, p, r: s.width * 0.06 * d + 4, warm)
                let ry = vanish.y + s.height * 0.4 * d
                c.fill(Path(CGRect(x: p.x - 3 * d - 1, y: ry - s.height * 0.12 * d, width: 6 * d + 2, height: s.height * 0.24 * d)),
                       with: .color(warm.opacity(0.35)))
            }
        }
        // tail lights going away and headlights coming
        for k in 0..<4 {
            let d = 0.35 + CGFloat(roll(k, 70, 60)) / 100
            let x = vanish.x + (k % 2 == 0 ? -1 : 1) * s.width * 0.12 * d
            let y = vanish.y + s.height * 0.12 * d
            let col = k % 2 == 0 ? Color(red: 1, green: 0.15, blue: 0.12) : Color(white: 0.95)
            for e in [-1.0, 1.0] {
                lamp(c, CGPoint(x: x + CGFloat(e) * s.width * 0.03 * d, y: y), r: s.width * 0.025 * d + 3, col)
            }
        }
        // a sign in the cover's colour
        let sign = CGRect(x: s.width * 0.12, y: s.height * 0.3, width: s.width * 0.14, height: s.height * 0.07)
        c.fill(Path(roundedRect: sign.insetBy(dx: -20, dy: -20), cornerRadius: 30),
               with: .radialGradient(Gradient(colors: [glow.opacity(0.6), glow.opacity(0)]), center: CGPoint(x: sign.midX, y: sign.midY), startRadius: 0, endRadius: sign.width))
        c.fill(Path(roundedRect: sign, cornerRadius: 6), with: .color(glow.opacity(0.85)))
        c.fill(Path(CGRect(x: sign.minX, y: s.height * 0.72, width: sign.width, height: s.height * 0.2)),
               with: .linearGradient(Gradient(colors: [glow.opacity(0.3), .clear]), startPoint: CGPoint(x: 0, y: s.height * 0.72), endPoint: CGPoint(x: 0, y: s.height * 0.92)))
    }

    /// Woods: tall trunks against a bright gap in the trees, light falling in shafts.
    private func woods(_ c: GraphicsContext, _ s: CGSize, glow: Color, sky: Color) {
        fill(c, s, Color(red: 0.16, green: 0.22, blue: 0.16), Color(red: 0.03, green: 0.05, blue: 0.03))
        let gap = CGPoint(x: s.width * 0.62, y: s.height * 0.28)
        c.fill(Path(CGRect(origin: .zero, size: s)),
               with: .radialGradient(Gradient(colors: [Color.white.opacity(0.85), glow.opacity(0.55), glow.opacity(0)]),
                                     center: gap, startRadius: 0, endRadius: s.width * 0.5))
        // shafts of light slanting down from the gap
        for k in 0..<5 {
            var shaft = Path()
            let x0 = gap.x + CGFloat(k - 2) * s.width * 0.05
            let spread = s.width * (0.03 + CGFloat(roll(k, 80, 4)) / 100)
            shaft.move(to: CGPoint(x: x0, y: gap.y))
            shaft.addLine(to: CGPoint(x: x0 - s.width * 0.22 - spread, y: s.height))
            shaft.addLine(to: CGPoint(x: x0 - s.width * 0.22 + spread, y: s.height))
            shaft.closeSubpath()
            c.fill(shaft, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.16), .clear]), startPoint: gap, endPoint: CGPoint(x: gap.x, y: s.height)))
        }
        // trunks: far ones pale and thin, near ones dark and wide
        for layer in 0..<3 {
            let n = [12, 8, 5][layer]
            for k in 0..<n {
                let seed = layer * 50 + k
                let w = s.width * [0.012, 0.03, 0.07][layer] * (0.7 + CGFloat(roll(seed, 81, 60)) / 100)
                let x = CGFloat(roll(seed, 82, 1000)) / 1000 * s.width
                let shade = [0.18, 0.08, 0.02][layer]
                c.fill(Path(CGRect(x: x - w / 2, y: 0, width: w, height: s.height)),
                       with: .color(Color(red: shade * 0.9, green: shade, blue: shade * 0.8).opacity([0.55, 0.8, 0.95][layer])))
            }
        }
        // the forest floor
        c.fill(Path(CGRect(x: 0, y: s.height * 0.86, width: s.width, height: s.height * 0.14)), with: .color(Color(white: 0.02).opacity(0.7)))
    }

    /// A harbour: the sun gone down over the water, a far shore with its lights, boats and their reflections.
    private func harbour(_ c: GraphicsContext, _ s: CGSize, glow: Color, sky: Color) {
        let horizon = s.height * 0.56
        c.fill(Path(CGRect(x: 0, y: 0, width: s.width, height: horizon)),
               with: .linearGradient(Gradient(colors: [Color(red: 0.12, green: 0.14, blue: 0.26), sky.opacity(0.6), glow.opacity(0.8)]),
                                     startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
        c.fill(Path(CGRect(x: 0, y: horizon, width: s.width, height: s.height - horizon)),
               with: .linearGradient(Gradient(colors: [glow.opacity(0.45), Color(red: 0.03, green: 0.05, blue: 0.1)]),
                                     startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: s.height)))
        let sun = CGPoint(x: s.width * 0.7, y: horizon)
        c.fill(Path(CGRect(origin: .zero, size: s)),
               with: .radialGradient(Gradient(colors: [Color.white.opacity(0.7), glow.opacity(0.5), glow.opacity(0)]),
                                     center: sun, startRadius: 0, endRadius: s.width * 0.35))
        // the sun's path across the water, broken into ripples
        for k in 0..<26 {
            let y = horizon + CGFloat(k) * (s.height - horizon) / 26
            let w = s.width * (0.04 + CGFloat(k) * 0.006) * (0.6 + CGFloat(roll(k, 90, 80)) / 100)
            c.fill(Path(CGRect(x: sun.x - w / 2 + CGFloat(roll(k, 91, 40) - 20), y: y, width: w, height: 2 + CGFloat(k) * 0.15)),
                   with: .color(Color.white.opacity(0.45 - Double(k) * 0.012)))
        }
        // the far shore, low and dark, with small lights
        var shore = Path()
        shore.move(to: CGPoint(x: 0, y: horizon))
        for k in 0...20 {
            let x = CGFloat(k) / 20 * s.width
            shore.addLine(to: CGPoint(x: x, y: horizon - s.height * (0.015 + CGFloat(roll(k, 92, 40)) / 1000) * (x < s.width * 0.45 ? 2.2 : 1)))
        }
        shore.addLine(to: CGPoint(x: s.width, y: horizon))
        shore.closeSubpath()
        c.fill(shore, with: .color(Color(white: 0.04).opacity(0.9)))
        let warm = Color(red: 1, green: 0.8, blue: 0.5)
        for k in 0..<18 {
            let x = CGFloat(roll(k, 93, 1000)) / 1000 * s.width * 0.6
            lamp(c, CGPoint(x: x, y: horizon - 3), r: 5, warm, 0.8)
            c.fill(Path(CGRect(x: x - 1, y: horizon + 2, width: 2, height: s.height * 0.08)), with: .color(warm.opacity(0.3)))
        }
        // a couple of boats: a dark hull, a mast light and its long reflection
        for k in 0..<3 {
            let x = s.width * (0.15 + CGFloat(k) * 0.28 + CGFloat(roll(k, 94, 8)) / 100)
            let y = horizon + s.height * (0.08 + CGFloat(k % 2) * 0.1)
            let w = s.width * (0.08 + CGFloat(k % 2) * 0.03)
            c.fill(Path(roundedRect: CGRect(x: x - w / 2, y: y - 6, width: w, height: 12), cornerRadius: 6), with: .color(Color(white: 0.03)))
            c.fill(Path(CGRect(x: x - 1, y: y - s.height * 0.16, width: 2, height: s.height * 0.16)), with: .color(Color(white: 0.05)))
            lamp(c, CGPoint(x: x, y: y - s.height * 0.16), r: 9, k == 1 ? Color(red: 1, green: 0.2, blue: 0.15) : warm)
            c.fill(Path(CGRect(x: x - 2, y: y + 6, width: 4, height: s.height * 0.14)),
                   with: .linearGradient(Gradient(colors: [warm.opacity(0.35), .clear]), startPoint: CGPoint(x: 0, y: y), endPoint: CGPoint(x: 0, y: y + s.height * 0.14)))
        }
    }

    // MARK: - rain

    /// Beads that land, sit and refresh, and a few drops that run down the glass leaving a trail.
    private func rain(_ c: GraphicsContext, _ s: CGSize, t: Double) {
        let scale = s.width / 1100
        for k in 0..<190 {
            let period = 5 + Double(roll(k, 40, 900)) / 100
            let phase = Double(roll(k, 41, 1000)) / 1000 * period
            let age = (t + phase).truncatingRemainder(dividingBy: period)
            let cycle = Int((t + phase) / period)
            let x = CGFloat(roll(k &* 7 &+ cycle, 42, 1000)) / 1000 * s.width
            let y = CGFloat(roll(k &* 7 &+ cycle, 43, 1000)) / 1000 * s.height
            let r = (0.8 + CGFloat(roll(k, 44, 30)) / 12) * scale
            if age < 0.16 {
                let p = CGFloat(age / 0.16)
                let rr = r * (1 + 2.2 * p)
                c.stroke(Path(ellipseIn: CGRect(x: x - rr, y: y - rr, width: 2 * rr, height: 2 * rr)), with: .color(Color.white.opacity(0.25 * (1 - p))), lineWidth: 0.6)
            }
            let fade = min(1, age / 0.15) * min(1, (period - age) / 0.8)
            Bead.draw(c, at: CGPoint(x: x, y: y), r: r, alpha: fade)
        }
        for k in 0..<6 {
            let speed = (30 + Double(roll(k, 50, 50))) * Double(scale)
            let span = Double(s.height) + 120
            let travel = (t * speed + Double(roll(k, 51, 1000)) / 1000 * span)
            let y = CGFloat(travel.truncatingRemainder(dividingBy: span)) - 60
            let x0 = CGFloat(roll(k &+ Int(travel / span), 52, 1000)) / 1000 * s.width
            let wob: (CGFloat) -> CGFloat = { yy in x0 + CGFloat(sin(Double(yy) * 0.03 + Double(k))) * 4 * scale }
            var trail = Path()
            trail.move(to: CGPoint(x: wob(y), y: y))
            var yy = y
            while yy > y - 160 * scale { yy -= 5; trail.addLine(to: CGPoint(x: wob(yy), y: yy)) }
            c.stroke(trail, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.16), .clear]),
                                                  startPoint: CGPoint(x: x0, y: y), endPoint: CGPoint(x: x0, y: y - 160 * scale)),
                     lineWidth: 2 * scale)
            Bead.draw(c, at: CGPoint(x: wob(y), y: y), r: 3.4 * scale, alpha: 1)
        }
    }
}

// MARK: - one line, written with a finger

/// One line of handwriting in the fog, drawn stroke by stroke as its words come. Drawn twice: once as the shape of
/// the cleared glass (a mask), once as the water around it (rims, beads, drips).
private struct FingerLine: View {
    enum Layer { case clear, water }

    let layout: FogHand.Layout
    let timing: [(t: Double, d: Double)]
    let em: CGFloat
    /// Finger width, in ems.
    let pen: CGFloat
    let clock: (Date) -> Double
    let layer: Layer
    let seed: Int

    private var pad: CGFloat { em * 0.3 }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { ctx in
            let t = clock(ctx.date)
            Canvas { c, _ in draw(c, t: t) }
        }
        .frame(width: layout.size.width * em + pad * 2, height: layout.size.height * em + pad * 2 + em * 0.9)
    }

    private func roll(_ a: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(a &* 131 &+ seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    private func point(_ p: CGPoint) -> CGPoint {
        CGPoint(x: pad + (p.x - layout.origin.x) * em, y: pad + (p.y - layout.origin.y) * em)
    }

    private func draw(_ c: GraphicsContext, t: Double) {
        let width = pen * em
        var trails: [(points: [CGPoint], drawn: CGFloat, full: Bool, id: Int)] = []
        var sid = 0
        for (j, word) in layout.words.enumerated() where j < timing.count {
            let p = max(0, min(1, (t - timing[j].t) / timing[j].d))
            var left = CGFloat(p) * word.length
            for stroke in word.strokes {
                sid += 1
                guard left > 0 else { break }
                let pts = stroke.points.map(point)
                let len = stroke.length * em
                trails.append((pts, min(left * em, len), left * em >= len, sid))
                left -= stroke.length
            }
        }
        switch layer {
        case .clear:
            for tr in trails { stamp(c, tr.points, upTo: tr.drawn, width: width, id: tr.id) }
            for tr in trails where tr.full { drip(c, tr.points, id: tr.id, t: t, width: width, clear: true) }
        case .water:
            // water pushed to the edges of the trail: a thin bright rim, open in the middle
            c.drawLayer { l in
                for tr in trails { stamp(l, tr.points, upTo: tr.drawn, width: width * 1.35, id: tr.id, color: Color.white.opacity(0.22)) }
                l.blendMode = .destinationOut
                for tr in trails { stamp(l, tr.points, upTo: tr.drawn, width: width * 0.95, id: tr.id, color: .black) }
            }
            for tr in trails { beads(c, tr.points, upTo: tr.drawn, width: width, id: tr.id) }
            for tr in trails where tr.full { drip(c, tr.points, id: tr.id, t: t, width: width, clear: false) }
            // the fingertip itself, on the stroke being drawn: a little more water where it's pressing
            if let last = trails.last, !last.full, let tip = at(last.points, last.drawn) {
                c.fill(Path(ellipseIn: CGRect(x: tip.x - width * 0.6, y: tip.y - width * 0.6, width: width * 1.2, height: width * 1.2)),
                       with: .radialGradient(Gradient(colors: [Color.white.opacity(0.0), Color.white.opacity(0.18)]), center: tip, startRadius: 0, endRadius: width * 0.6))
            }
        }
    }

    /// The trail as overlapping dabs, wider where the finger first presses and wavering a little, as a real one does.
    private func stamp(_ c: GraphicsContext, _ pts: [CGPoint], upTo drawn: CGFloat, width: CGFloat, id: Int, color: Color = .black) {
        var path = Path()
        var travelled: CGFloat = 0
        var next: CGFloat = 0
        let step = max(1, width * 0.18)
        for k in 1..<max(1, pts.count) where k < pts.count {
            let a = pts[k - 1], b = pts[k]
            let seg = hypot(b.x - a.x, b.y - a.y)
            while next <= travelled + seg, next <= drawn {
                let f = seg > 0 ? (next - travelled) / seg : 0
                let p = CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
                let press = 1 + 0.22 * max(0, 1 - next / (width * 1.5))
                let waver = 1 + 0.08 * sin(next / width * 1.7 + CGFloat(id))
                let r = width / 2 * press * waver
                path.addEllipse(in: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r))
                next += step
            }
            travelled += seg
        }
        c.fill(path, with: .color(color))
    }

    private func at(_ pts: [CGPoint], _ distance: CGFloat) -> CGPoint? {
        var travelled: CGFloat = 0
        for k in 1..<max(1, pts.count) where k < pts.count {
            let a = pts[k - 1], b = pts[k]
            let seg = hypot(b.x - a.x, b.y - a.y)
            if travelled + seg >= distance {
                let f = seg > 0 ? (distance - travelled) / seg : 0
                return CGPoint(x: a.x + (b.x - a.x) * f, y: a.y + (b.y - a.y) * f)
            }
            travelled += seg
        }
        return pts.last
    }

    /// Beads of water collected along both edges of the trail.
    private func beads(_ c: GraphicsContext, _ pts: [CGPoint], upTo drawn: CGFloat, width: CGFloat, id: Int) {
        var travelled: CGFloat = 0
        var n = 0
        let gap = width * 0.9
        var next = gap * 0.5
        for k in 1..<max(1, pts.count) where k < pts.count {
            let a = pts[k - 1], b = pts[k]
            let seg = hypot(b.x - a.x, b.y - a.y)
            guard seg > 0 else { continue }
            let nx = -(b.y - a.y) / seg, ny = (b.x - a.x) / seg
            while next <= travelled + seg, next <= drawn {
                let f = (next - travelled) / seg
                n += 1
                if roll(id * 977 + n, 70, 3) != 0 {
                    let side: CGFloat = roll(id * 977 + n, 71, 2) == 0 ? 1 : -1
                    let r = width * (0.1 + CGFloat(roll(id * 977 + n, 72, 20)) / 100)
                    let off = width * 0.55 + r * 0.6
                    let p = CGPoint(x: a.x + (b.x - a.x) * f + nx * off * side, y: a.y + (b.y - a.y) * f + ny * off * side)
                    Bead.draw(c, at: p, r: r, alpha: 0.9)
                }
                next += gap * (0.6 + CGFloat(roll(id * 977 + n, 73, 80)) / 100)
            }
            travelled += seg
        }
    }

    /// Some strokes, a while after they're written, shed a drop from their lowest point that runs down the glass.
    private func drip(_ c: GraphicsContext, _ pts: [CGPoint], id: Int, t: Double, width: CGFloat, clear: Bool) {
        guard roll(id, 80, 6) == 0, let low = pts.max(by: { $0.y < $1.y }) else { return }
        // when the stroke was finished isn't known here; the drop follows the line's own clock instead
        let start = Double(roll(id, 81, 900)) / 100 + 1.5
        let age = t.truncatingRemainder(dividingBy: 1000) - (timing.first?.t ?? 0) - start
        guard age > 0 else { return }
        let len = em * (0.2 + CGFloat(roll(id, 82, 110)) / 100) * CGFloat(min(1, pow(age / (3 + Double(roll(id, 83, 5))), 0.7)))
        var path = Path()
        path.move(to: low)
        var y: CGFloat = 0
        while y < len {
            y += 2
            path.addLine(to: CGPoint(x: low.x + sin(y * 0.15 + CGFloat(id)) * width * 0.08, y: low.y + y))
        }
        if clear {
            c.stroke(path, with: .color(.black), style: StrokeStyle(lineWidth: width * 0.32, lineCap: .round))
        } else {
            c.stroke(path, with: .color(Color.white.opacity(0.12)), style: StrokeStyle(lineWidth: width * 0.42, lineCap: .round))
            Bead.draw(c, at: CGPoint(x: low.x, y: low.y + len), r: width * 0.3, alpha: 1)
        }
    }
}

// MARK: - water drops

private enum Bead {
    /// A drop on glass: a dark edge below, the light coming through it, and a bright catch at the top.
    static func draw(_ c: GraphicsContext, at p: CGPoint, r: CGFloat, alpha: Double) {
        guard r > 0.3, alpha > 0 else { return }
        c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r * 0.75, width: 2 * r, height: 2 * r)), with: .color(Color.black.opacity(0.28 * alpha)))
        c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
               with: .radialGradient(Gradient(colors: [Color.white.opacity(0.06 * alpha), Color.white.opacity(0.32 * alpha)]),
                                     center: CGPoint(x: p.x, y: p.y + r * 0.3), startRadius: 0, endRadius: r))
        c.fill(Path(ellipseIn: CGRect(x: p.x - r * 0.45, y: p.y - r * 0.62, width: r * 0.5, height: r * 0.38)), with: .color(Color.white.opacity(0.75 * alpha)))
    }
}

// MARK: - handwriting

/// Letters as finger strokes: each character of a handwriting face is drawn into a bitmap once and traced into
/// centre-line strokes, in ems (y down from the baseline). Lines are laid out from those, wrapped at word breaks.
@MainActor
enum FogHand {
    struct Stroke { let points: [CGPoint]; let length: CGFloat }
    struct Glyph { let strokes: [Stroke]; let advance: CGFloat }
    struct Word { let strokes: [Stroke]; let length: CGFloat }
    struct Layout { let words: [Word]; let size: CGSize; let origin: CGPoint }

    private static let px: CGFloat = 100
    private static let face: CTFont = {
        for name in ["BradleyHandITCTT-Bold", "Noteworthy-Light", "MarkerFelt-Thin"] {
            let f = CTFontCreateWithName(name as CFString, px, nil)
            if (CTFontCopyPostScriptName(f) as String) == name { return f }
        }
        return CTFontCreateWithName("Helvetica" as CFString, px, nil)
    }()

    private static var glyphs: [Character: Glyph] = [:]
    private static var layouts: [String: Layout] = [:]

    static func glyph(_ ch: Character) -> Glyph {
        if let g = glyphs[ch] { return g }
        let attr = NSAttributedString(string: String(ch), attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): face,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: 1, alpha: 1),
        ])
        let line = CTLineCreateWithAttributedString(attr)
        let advance = CGFloat(CTLineGetTypographicBounds(line, nil, nil, nil))
        let pad = 24, w = Int(advance) + pad * 2, h = 180, baseline = 55
        var strokes: [Stroke] = []
        if ch != " ", w > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) {
            ctx.setFillColor(gray: 0, alpha: 1)
            ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
            ctx.textPosition = CGPoint(x: pad, y: baseline)
            CTLineDraw(line, ctx)
            if let data = ctx.data {
                let bytes = data.bindMemory(to: UInt8.self, capacity: w * h)
                let mask = (0..<(w * h)).map { bytes[$0] > 110 }
                strokes = StrokeTracer.strokes(mask: mask, width: w, height: h, shortest: 5).map { s in
                    let pts = s.map { CGPoint(x: (CGFloat($0.x) - CGFloat(pad)) / px, y: (CGFloat($0.y) - CGFloat(h - baseline)) / px) }
                    let len = zip(pts, pts.dropFirst()).reduce(CGFloat(0)) { $0 + hypot($1.1.x - $1.0.x, $1.1.y - $1.0.y) }
                    return Stroke(points: pts, length: len)
                }
            }
        }
        let g = Glyph(strokes: strokes, advance: advance / px)
        glyphs[ch] = g
        return g
    }

    /// A line in handwriting, wrapped to `maxWidth` ems, each word's strokes in writing order.
    static func layout(_ text: String, maxWidth: CGFloat) -> Layout {
        let key = "\(text)|\(Int(maxWidth * 10))"
        if let l = layouts[key] { return l }
        let space = glyph(" ").advance
        let rowHeight: CGFloat = 1.05
        var words: [Word] = []
        var x: CGFloat = 0, row: CGFloat = 0
        var widest: CGFloat = 0
        for raw in text.split(separator: " ") {
            let width = raw.reduce(CGFloat(0)) { $0 + glyph($1).advance }
            if x > 0, x + width > maxWidth { widest = max(widest, x - space); x = 0; row += 1 }
            var strokes: [Stroke] = []
            var cx = x
            for ch in raw {
                let g = glyph(ch)
                strokes += g.strokes.map { s in Stroke(points: s.points.map { CGPoint(x: $0.x + cx, y: $0.y + row * rowHeight) }, length: s.length) }
                cx += g.advance
            }
            words.append(Word(strokes: strokes, length: strokes.reduce(0) { $0 + $1.length }))
            x = cx + space
        }
        widest = max(widest, x - space)
        let l = Layout(words: words, size: CGSize(width: widest, height: row * rowHeight + 1.0), origin: CGPoint(x: 0, y: -0.75))
        layouts[key] = l
        return l
    }
}

// MARK: - leaving

private struct FogBack: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: amount * 14).opacity(1 - amount)
    }
}

/// Writing washed off by a splash: it swims and dissolves under the water.
private struct Washed: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.blur(radius: amount * 12).scaleEffect(1 + amount * 0.06).opacity(1 - amount)
    }
}

/// A splash of water thrown against the glass.
private struct Splash: Equatable {
    let at: Date
    /// Where it hits, as a share of the window.
    let point: CGPoint
    let seed: Int
}

/// The splash, drawn twice like the writing: once as the glass it clears (a mask), once as the water itself. A sheet
/// of water bursts out from where it hits, flinging droplets; the sheet sags and runs down in rivulets, the glass it
/// covered clears to the view outside, and the fog creeps back over it in a few seconds.
private struct SplashLayer: View {
    let splash: Splash?
    let layer: FingerLine.Layer

    private static let life = 4.2

    var body: some View {
        if let splash {
            TimelineView(.animation(minimumInterval: 1 / 60)) { ctx in
                let a = ctx.date.timeIntervalSince(splash.at)
                Canvas { c, s in
                    guard a >= 0, a < Self.life else { return }
                    draw(c, s, splash: splash, a: a)
                }
            }
            .allowsHitTesting(false)
        }
    }

    private func noise(_ k: Int, _ salt: Int) -> CGFloat {
        let v = sin(Double(k * 131 + salt * 7919 + (splash?.seed ?? 0) * 17) * 12.9898) * 43758.5453
        return CGFloat(v - v.rounded(.down))
    }

    private func draw(_ c: GraphicsContext, _ s: CGSize, splash: Splash, a: Double) {
        let scale = s.width / 1100
        let p = CGPoint(x: splash.point.x * s.width, y: splash.point.y * s.height)
        let rMax = s.width * 0.22
        let r = rMax * CGFloat(1 - exp(-a * 9))
        // after the first moment the sheet sags and runs
        let sag = CGFloat(max(0, a - 0.25) * max(0, a - 0.25)) * s.height * 0.16
        // the glass it cleared fogs back over
        let clear = a < 1 ? 1.0 : max(0, 1 - (a - 1) / 2.8)

        // the sheet: an uneven splash shape, lobed, stretched downward as it runs
        var sheet = Path()
        // its edge: a few overlapping bulges, smooth like water rather than torn
        let n = 90
        let sd = Double(splash.seed)
        for k in 0...n {
            let th = Double(k % n) / Double(n) * 2 * .pi
            let lobe = 0.86 + 0.11 * CGFloat(sin(th * 3 + sd)) + 0.07 * CGFloat(sin(th * 5 + sd * 2.3)) + 0.04 * CGFloat(sin(th * 9 + sd * 0.7))
            let down = sin(th) > 0 ? CGFloat(sin(th)) * sag : sag * 0.35
            let pt = CGPoint(x: p.x + r * lobe * CGFloat(cos(th)), y: p.y + r * lobe * CGFloat(sin(th)) * 0.86 + down)
            if k == 0 { sheet.move(to: pt) } else { sheet.addLine(to: pt) }
        }
        sheet.closeSubpath()

        // rivulets running down from its lower edge
        var runs: [(x: CGFloat, top: CGFloat, len: CGFloat, w: CGFloat)] = []
        for k in 0..<8 {
            let x = p.x + (noise(k, 2) - 0.5) * r * 1.5
            let top = p.y + r * 0.6 + sag
            let len = CGFloat(max(0, a - 0.2)) * s.height * (0.18 + 0.3 * noise(k, 3))
            runs.append((x, top, len, rMax * (0.03 + 0.05 * noise(k, 4))))
        }

        switch layer {
        case .clear:
            c.drawLayer { l in
                l.addFilter(.blur(radius: max(2, rMax * 0.04)))
                l.fill(sheet, with: .color(.black.opacity(clear)))
                for run in runs where run.len > 0 {
                    l.fill(Path(roundedRect: CGRect(x: run.x - run.w / 2, y: run.top - run.w, width: run.w, height: run.len + run.w),
                                cornerRadius: run.w / 2), with: .color(.black.opacity(clear)))
                }
            }
        case .water:
            // the hit: a quick bright ring
            if a < 0.25 {
                let q = CGFloat(a / 0.25)
                let rr = rMax * (0.3 + 0.9 * q)
                c.stroke(Path(ellipseIn: CGRect(x: p.x - rr, y: p.y - rr * 0.86, width: 2 * rr, height: 2 * rr * 0.86)),
                         with: .color(.white.opacity(0.5 * Double(1 - q))), lineWidth: 2.5 * scale)
            }
            // the sheet's edge and a sheen over it while it's wet
            let wet = a < 2.2 ? 1.0 : max(0, 1 - (a - 2.2) / 1.2)
            c.fill(sheet, with: .radialGradient(Gradient(colors: [.white.opacity(0.1 * wet), .white.opacity(0.02 * wet)]),
                                                center: p, startRadius: 0, endRadius: max(1, r)))
            c.stroke(sheet, with: .color(.white.opacity(0.16 * wet)), lineWidth: 1.2 * scale)
            // rivulets: their edges and the drop at each head
            for run in runs where run.len > 4 {
                let rect = CGRect(x: run.x - run.w / 2, y: run.top, width: run.w, height: run.len)
                c.stroke(Path(roundedRect: rect, cornerRadius: run.w / 2), with: .color(.white.opacity(0.18 * wet)), lineWidth: 1)
                Bead.draw(c, at: CGPoint(x: run.x, y: run.top + run.len), r: run.w * 0.75, alpha: wet)
            }
            // droplets flung out from the hit, slowing, then sliding a little
            for k in 0..<48 {
                let th = Double(noise(k, 5)) * 2 * .pi
                let v = rMax * (0.85 + 1.3 * noise(k, 6))
                let d = v * CGFloat(1 - exp(-a * 7))
                let slide = CGFloat(max(0, a - 0.4) * max(0, a - 0.4)) * 40 * scale * noise(k, 7)
                let at = CGPoint(x: p.x + d * CGFloat(cos(th)), y: p.y + d * CGFloat(sin(th)) * 0.86 + slide)
                let rr = (1.6 + 5 * noise(k, 8) * noise(k, 8)) * scale
                let fade = a < 3.2 ? 1.0 : max(0, 1 - (a - 3.2))
                Bead.draw(c, at: at, r: rr, alpha: fade)
            }
        }
    }
}

private struct WipeOff: ViewModifier {
    let amount: CGFloat
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { g in
                LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.15)], startPoint: .leading, endPoint: .trailing)
                    .frame(width: g.size.width * 1.3)
                    .offset(x: amount * g.size.width * 1.3 - g.size.width * 0.15)
            }
        }
    }
}
