import AppKit
import LytCore
import SwiftUI

/// The lock-screen card's drawing: a small retro music player with a click wheel, wired earbuds whose cords loop down
/// into its jack, and the line being sung between the earbuds. Our own drawing, Apple-like materials, no Apple marks.
/// Pure: everything comes in as values and closures, so it can be rendered with sample data (`renderSamples`).
/// Landscape: the player on the left, the lyric on the right, the cords tangled across. Drawn on a fixed 1580 × 890 design canvas and scaled to fit whatever height the lock screen leaves free.
struct PlayerCard: View {
    static let design = CGSize(width: 1580, height: 890)
    /// The part of the canvas that has something on it (the sketch's margins trimmed): what the window shows, so it all
    /// comes out as large as the space allows.
    static let visible = CGRect(x: 85 * 1580.0 / 1344, y: 62 * 1580.0 / 1344, width: 1180 * 1580.0 / 1344, height: 655 * 1580.0 / 1344)

    let now: NowPlaying
    let art: NSImage?
    /// `renderEarphones`, made once per card.
    let earphones: NSImage?
    /// The line being sung; nil shows the title and artist instead (lyrics off, or none for this song).
    let lyric: String?
    let nextLyric: String?
    let lineID: Int
    let finish: LockScreenFinish
    let level: Float
    let outputName: String
    let settable: Bool
    let setVolume: (Float) -> Void
    let previous: () -> Void
    let playPause: () -> Void
    let next: () -> Void

    var body: some View {
        GeometryReader { g in
            let v = Self.visible
            let s = min(g.size.width / v.width, g.size.height / v.height)
            canvas.offset(x: -v.minX, y: -v.minY)
                .frame(width: v.width, height: v.height, alignment: .topLeading)
                .scaleEffect(s).frame(width: g.size.width, height: g.size.height)
        }
    }

    /// The whole thing at design size.
    var canvas: some View {
        let f = Finish(finish)
        return ZStack(alignment: .topLeading) {
            if let earphones {
                // the cast shadow is the render's own outline, blurred and dropped a little, as if the cable lay on the screen
                Image(nsImage: earphones).resizable().interpolation(.high)
                    .frame(width: Self.design.width, height: Self.design.height)
                    .shadow(color: .black.opacity(0.45), radius: 5, x: 2, y: 8)
            }
            lyricArea.position(x: Layout.lyric.midX, y: Layout.lyric.midY)
            player(f).frame(width: Layout.body.width, height: Layout.body.height)
                .position(x: Layout.body.midX, y: Layout.body.midY)
            if settable, !outputName.isEmpty {
                Label(outputName, systemImage: "speaker.wave.2.fill")
                    .font(.system(size: 19, weight: .medium))
                    .foregroundStyle(.white.opacity(0.8))
                    .shadow(color: .black.opacity(0.5), radius: 4)
                    .lineLimit(1)
                    .frame(width: 360)
                    .position(x: Layout.body.midX, y: Layout.body.maxY + 34)
            }
        }
        .frame(width: Self.design.width, height: Self.design.height)
    }

    // MARK: Lyric

    private var lyricArea: some View {
        ZStack {
            VStack(alignment: .leading, spacing: 6) {
                if let lyric {
                    Text(lyric).font(.system(size: 48, weight: .bold))
                        .lineLimit(2).minimumScaleFactor(0.6)
                    if let nextLyric {
                        Text(nextLyric).font(.system(size: 33, weight: .regular)).opacity(0.62).lineLimit(1)
                    }
                } else {
                    Text(now.title).font(.system(size: 48, weight: .bold)).lineLimit(2).minimumScaleFactor(0.6)
                    Text(now.artist).font(.system(size: 33, weight: .regular)).opacity(0.65).lineLimit(1)
                }
            }
            .multilineTextAlignment(.leading)
            .id(lyric == nil ? -2 : lineID)
            .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 14)),
                                    removal: .opacity.combined(with: .offset(y: -14))))
        }
        .frame(width: Layout.lyric.width, height: Layout.lyric.height, alignment: .leading)
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.5), radius: 6, y: 1)
        .animation(.easeInOut(duration: 0.45), value: lyric == nil ? -2 : lineID)
    }

    // MARK: Body

    private func player(_ f: Finish) -> some View {
        let shape = RoundedRectangle(cornerRadius: 26, style: .continuous)
        return VStack(spacing: 0) {
            Screen(now: now, art: art).padding(.top, 15)
            Spacer(minLength: 0)
            ClickWheel(finish: f, level: level, settable: settable, setVolume: setVolume,
                       previous: previous, playPause: playPause, next: next)
                .padding(.bottom, 40)
        }
        .frame(maxWidth: .infinity)
        .background {
            shape.fill(LinearGradient(colors: f.body, startPoint: .top, endPoint: .bottom))
                .overlay {
                    // gloss: a soft sheen over the top half, like polished plastic
                    shape.inset(by: 2).fill(LinearGradient(stops: [.init(color: .white.opacity(f.gloss), location: 0),
                                                                    .init(color: .white.opacity(f.gloss * 0.25), location: 0.45),
                                                                    .init(color: .clear, location: 0.55)],
                                                           startPoint: .top, endPoint: .bottom))
                }
                .overlay {
                    // the sides catch less light, like a curved metal back
                    shape.fill(LinearGradient(stops: [.init(color: .black.opacity(0.09), location: 0), .init(color: .clear, location: 0.12),
                                                      .init(color: .clear, location: 0.88), .init(color: .black.opacity(0.09), location: 1)],
                                              startPoint: .leading, endPoint: .trailing))
                }
                .overlay { shape.strokeBorder(LinearGradient(colors: f.edge, startPoint: .top, endPoint: .bottom), lineWidth: 1.5) }
                .shadow(color: .black.opacity(0.4), radius: 18, y: 10)
        }
    }
}

// MARK: - Layout

/// Places are traced from the 1344 × 756 reference sketch and scaled up by `k`.
private enum Layout {
    static let k: CGFloat = 1580.0 / 1344
    static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * k, y: y * k) }
    static func path(_ p: [(CGFloat, CGFloat)]) -> [CGPoint] { p.map { P($0.0, $0.1) } }

    static let body = CGRect(x: 255 * k, y: 337 * k, width: 195 * k, height: 328 * k)
    static let lyric = CGRect(x: 720 * k, y: 150 * k, width: 530, height: 210)
    static let plugX = 418 * k
    /// the top of the plug, where its cable leaves it
    static let plugTop = P(418, 285)
    static let splitter = P(745, 552)
    /// the splitter lies along the cable, from its lower left (one cable) to its upper right (two)
    static let splitterAngle = atan2(-31.0, 40.0)

    static let leftBud = Earphones3D.Bud(head: P(232, 125), stemEnd: P(160, 203))
    static let rightBud = Earphones3D.Bud(head: P(1112, 110), stemEnd: P(1192, 180))

    /// Every visible strand of the sketch, traced. Ends hide behind the player, in the splitter or under another strand.
    static let cords: [Earphones3D.Cord] = [
        // from the plug: up in an arc, down past the player, round the bottom, up into a wide loop, back behind the player
        .init(points: path([(418, 285), (420, 262), (432, 245), (450, 238), (470, 236), (490, 240), (512, 252), (527, 275),
                            (533, 300), (533, 330), (525, 365), (512, 400), (500, 435), (491, 470), (490, 500), (495, 530),
                            (508, 560), (530, 585), (560, 598), (600, 601), (640, 597), (668, 582), (690, 555), (700, 520),
                            (700, 485), (690, 450), (672, 425), (645, 410), (610, 407), (575, 415), (548, 432), (520, 455),
                            (495, 480), (470, 505), (440, 527), (410, 540)]), z: 6),
        // from behind the player, through the knot, into the splitter
        .init(points: path([(410, 430), (450, 432), (480, 433), (512, 440), (540, 455), (556, 468), (568, 476), (582, 474),
                            (593, 483), (592, 497), (580, 504), (567, 497), (567, 484), (581, 479), (597, 492), (610, 507), (640, 527), (675, 547),
                            (705, 562), (735, 559)]), z: 9),
        // the low loop hanging from the knot
        .init(points: path([(574, 486), (562, 500), (550, 525), (545, 565), (550, 605), (568, 642), (603, 667), (645, 668),
                            (676, 650), (693, 620), (696, 590), (686, 560), (667, 536), (636, 515), (603, 500), (586, 492)]), z: 4),
        // splitter to the right earbud: along the bottom, round the right, an S, up to the stem
        .init(points: path([(755, 545), (785, 515), (810, 502), (850, 497), (900, 515), (940, 540), (1000, 560), (1060, 565),
                            (1120, 555), (1160, 530), (1178, 500), (1175, 470), (1150, 447), (1115, 445), (1080, 455),
                            (1050, 458), (1020, 445), (1002, 420), (1000, 395), (1020, 368), (1060, 350), (1100, 342),
                            (1140, 335), (1180, 310), (1200, 280), (1208, 250), (1205, 215), (1192, 180)]), z: 8),
        // the second strand from the splitter: up, a loop down and round, tucking under the first
        .init(points: path([(755, 548), (790, 528), (820, 510), (860, 488), (890, 480), (912, 490), (930, 520), (945, 560),
                            (960, 595), (985, 618), (1020, 620), (1050, 600), (1080, 560), (1100, 520), (1110, 480),
                            (1105, 450), (1090, 425), (1065, 413), (1035, 410), (1006, 412)]), z: 3),
        // the left earbud's cord: down its side and behind the player
        .init(points: path([(160, 203), (140, 225), (127, 255), (122, 285), (126, 315), (143, 345), (180, 370), (225, 388),
                            (255, 398), (290, 405)]), z: 7),
        // a loose loop on the left, out from behind the player and back
        .init(points: path([(290, 500), (255, 500), (215, 497), (170, 482), (132, 448), (107, 400), (100, 350), (110, 310),
                            (140, 288), (180, 280), (215, 278), (238, 288), (250, 310), (247, 345), (228, 378), (200, 410),
                            (178, 445), (175, 485), (192, 522), (220, 545), (255, 555), (290, 557)]), z: 5),
    ]
}

// MARK: - Finish

private struct Finish {
    let body: [Color], edge: [Color], gloss: Double
    let wheel: [Color], wheelEdge: Color, mark: Color, button: [Color], arc: Color, pressed: Color

    init(_ f: LockScreenFinish) {
        switch f {
        case .white:
            // brushed silver front, white wheel, silver centre button
            body = [Color(white: 0.9), Color(white: 0.8)]
            edge = [Color(white: 0.97), Color(white: 0.62)]
            gloss = 0.35
            wheel = [Color(white: 0.995), Color(white: 0.95)]
            wheelEdge = Color(white: 0.76)
            mark = Color(white: 0.58)
            button = [Color(white: 0.86), Color(white: 0.76)]
            arc = Color(white: 0.4)
            pressed = Color.black.opacity(0.06)
        case .graphite:
            body = [Color(white: 0.34), Color(white: 0.17)]
            edge = [Color(white: 0.6), Color(white: 0.1)]
            gloss = 0.22
            wheel = [Color(white: 0.27), Color(white: 0.19)]
            wheelEdge = Color(white: 0.09)
            mark = Color(white: 0.78)
            button = [Color(white: 0.36), Color(white: 0.24)]
            arc = Color(white: 0.92)
            pressed = Color.white.opacity(0.08)
        }
    }
}

// MARK: - Earbuds and cords

extension PlayerCard {
    /// The earbuds, cords, splitter and plug as a 3D render (`Earphones3D`), at `scale` pixels per design point.
    /// Done once when the card is made; nil if the Mac can't render (the card then shows without them).
    @MainActor static func renderEarphones(scale: CGFloat) -> NSImage? {
        Earphones3D.render(size: design, scale: scale, cords: Layout.cords, buds: [Layout.leftBud, Layout.rightBud],
                           splitter: Layout.splitter, splitterAngle: Layout.splitterAngle, plug: Layout.plugTop)
    }
}

// MARK: - Screen

/// The lit screen: a small header, the cover, title and artist, progress with elapsed and remaining time.
private struct Screen: View {
    let now: NowPlaying
    let art: NSImage?
    private let ink = Color(white: 0.1)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 4, style: .continuous)
        VStack(spacing: 0) {
            // header: a grey bar with the title of the view and a play mark
            HStack(spacing: 4) {
                Text("Now playing").font(.system(size: 9.5, weight: .semibold))
                Spacer(minLength: 0)
                Image(systemName: now.playing ? "play.fill" : "pause.fill").font(.system(size: 7, weight: .bold)).opacity(0.7)
            }
            .padding(.horizontal, 6)
            .frame(height: 16)
            .background(LinearGradient(colors: [Color(white: 0.93), Color(white: 0.78)], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .bottom) { Rectangle().fill(Color(white: 0.55)).frame(height: 0.6) }

            HStack(alignment: .center, spacing: 10) {
                Group {
                    if let art { Image(nsImage: art).resizable().scaledToFill() } else { ink.opacity(0.15) }
                }
                .frame(width: 72, height: 72)
                .clipped()
                .shadow(color: .black.opacity(0.3), radius: 1.5, y: 1)
                VStack(alignment: .leading, spacing: 2) {
                    Text(now.title).font(.system(size: 11.5, weight: .bold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(now.artist).font(.system(size: 10)).opacity(0.75).lineLimit(1)
                    Text(now.album).font(.system(size: 10)).opacity(0.75).lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9).padding(.top, 10)

            Spacer(minLength: 0)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let pos = now.position(at: ctx.date)
                let p = now.duration > 0 ? min(1, pos / now.duration) : 0
                HStack(spacing: 6) {
                    Text(Self.time(pos))
                    // a glossy blue bar in a pale groove
                    Capsule().fill(LinearGradient(colors: [Color(white: 0.8), Color(white: 0.92)], startPoint: .top, endPoint: .bottom))
                        .overlay(alignment: .leading) {
                            GeometryReader { g in
                                Capsule().fill(LinearGradient(colors: [Color(red: 0.62, green: 0.8, blue: 0.98),
                                                                       Color(red: 0.25, green: 0.52, blue: 0.86)],
                                                              startPoint: .top, endPoint: .bottom))
                                    .frame(width: max(7, g.size.width * p))
                            }
                        }
                        .overlay { Capsule().strokeBorder(Color(white: 0.6), lineWidth: 0.5) }
                        .frame(height: 7)
                    Text("-" + Self.time(max(0, now.duration - pos)))
                }
                .font(.system(size: 9, weight: .semibold).monospacedDigit())
            }
            .padding(.horizontal, 7).padding(.bottom, 10)
        }
        .foregroundStyle(ink)
        .frame(width: 190, height: 140)
        .background(LinearGradient(colors: [.white, Color(white: 0.93)], startPoint: .top, endPoint: .bottom))
        .overlay {
            // the glass over the screen
            LinearGradient(stops: [.init(color: .white.opacity(0.22), location: 0), .init(color: .clear, location: 0.4)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .allowsHitTesting(false)
        }
        .clipShape(shape)
        .padding(5)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(LinearGradient(colors: [Color(white: 0.2), Color(white: 0.05)], startPoint: .top, endPoint: .bottom)))
        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(.white.opacity(0.25), lineWidth: 0.7))
    }

    static func time(_ s: Double) -> String {
        let t = Int(s.rounded(.down))
        return String(format: "%d:%02d", t / 60, t % 60)
    }
}

// MARK: - Click wheel

/// Tap the left, right or bottom of the ring for previous, next, play/pause; the centre for play/pause.
/// Drag round the ring for the volume: clockwise louder, one full turn from silent to full; an arc shows the level.
/// One gesture handles all of it, so the first click on the lock screen always lands.
private struct ClickWheel: View {
    let finish: Finish
    let level: Float
    let settable: Bool
    let setVolume: (Float) -> Void
    let previous: () -> Void
    let playPause: () -> Void
    let next: () -> Void

    private static let size: CGFloat = 146
    private static let hub: CGFloat = 52
    private enum Zone { case top, left, right, bottom, centre }

    @State private var turning: Float?
    @State private var lastAngle: Double?
    @State private var pressed: Zone?
    @State private var arcShown = false
    @State private var arcPing = 0

    var body: some View {
        let R = Self.size / 2
        let mid = (R + Self.hub / 2) / 2 + 1
        let shown = turning ?? level
        ZStack {
            Circle().fill(LinearGradient(colors: finish.wheel, startPoint: .top, endPoint: .bottom))
                .overlay { Circle().strokeBorder(finish.wheelEdge, lineWidth: 1) }
                .shadow(color: .black.opacity(0.12), radius: 1, y: 1)
            if let z = pressed, z != .centre {
                // a soft press on the quarter that was touched
                Circle().trim(from: 0, to: 0.25).stroke(finish.pressed, lineWidth: R - Self.hub / 2)
                    .frame(width: 2 * mid, height: 2 * mid)
                    .rotationEffect(.degrees(Self.angle(z) - 45))
            }
            if settable {
                Circle().trim(from: 0, to: CGFloat(shown))
                    .stroke(finish.arc.opacity(0.85), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .frame(width: 2 * mid, height: 2 * mid)
                    .rotationEffect(.degrees(-90))
                    .opacity(arcShown ? 1 : 0)
                    .animation(.easeOut(duration: 0.35), value: arcShown)
                mark("speaker.wave.2.fill", size: 12).offset(y: -mid)
            }
            mark("backward.end.fill", size: 12).offset(x: -mid)
            mark("forward.end.fill", size: 12).offset(x: mid)
            mark("playpause.fill", size: 12).offset(y: mid)
            Circle().fill(LinearGradient(colors: finish.button, startPoint: .top, endPoint: .bottom))
                .overlay { Circle().strokeBorder(finish.wheelEdge, lineWidth: 1) }
                .overlay { if pressed == .centre { Circle().fill(finish.pressed) } }
                .shadow(color: .black.opacity(0.15), radius: 1.5, y: 1)
                .frame(width: Self.hub, height: Self.hub)
        }
        .frame(width: Self.size, height: Self.size)
        .contentShape(Circle())
        .gesture(DragGesture(minimumDistance: 0).onChanged(changed).onEnded(ended))
        .onChange(of: level) { arcPing += 1 }
        .task(id: arcPing) {
            guard arcPing > 0 else { return }
            arcShown = true
            try? await Task.sleep(for: .seconds(1.6))
            if !Task.isCancelled, turning == nil { arcShown = false }
        }
    }

    private func mark(_ symbol: String, size: CGFloat) -> some View {
        Image(systemName: symbol).font(.system(size: size - 1, weight: .medium)).foregroundStyle(finish.mark)
            .allowsHitTesting(false)
    }

    private static func angle(_ z: Zone) -> Double {
        switch z { case .right: 0; case .bottom: 90; case .left: 180; case .top, .centre: 270 }
    }

    private func zone(_ p: CGPoint) -> Zone? {
        let c = Self.size / 2
        let dx = p.x - c, dy = p.y - c
        let r = hypot(dx, dy)
        if r <= Self.hub / 2 { return .centre }
        if r > c + 4 { return nil }
        let a = atan2(dy, dx) * 180 / .pi // y points down, so clockwise is positive
        switch a {
        case -45..<45: return .right
        case 45..<135: return .bottom
        case -135 ..< -45: return .top
        default: return .left
        }
    }

    private func changed(_ g: DragGesture.Value) {
        let c = Self.size / 2
        let a = atan2(g.location.y - c, g.location.x - c)
        if turning == nil {
            let start = zone(g.startLocation)
            if pressed == nil { pressed = start }
            // a turn starts once the finger has moved on the ring, not on the centre button
            if settable, let start, start != .centre, hypot(g.translation.width, g.translation.height) > 8 {
                turning = level
                pressed = nil
                arcShown = true
            }
        }
        if var v = turning, let last = lastAngle, hypot(g.location.x - c, g.location.y - c) > 12 {
            var d = a - last
            if d > .pi { d -= 2 * .pi } else if d < -.pi { d += 2 * .pi }
            v = min(1, max(0, v + Float(d / (2 * .pi))))
            turning = v
            setVolume(v)
        }
        lastAngle = a
    }

    private func ended(_ g: DragGesture.Value) {
        if turning == nil, let z = zone(g.startLocation), hypot(g.translation.width, g.translation.height) <= 8 {
            switch z {
            case .left: previous()
            case .right: next()
            case .bottom, .centre: playPause()
            case .top: break
            }
        }
        if turning != nil { arcPing += 1 }
        turning = nil
        lastAngle = nil
        pressed = nil
    }
}

// MARK: - Sample renders (testing only)

extension PlayerCard {
    /// LYT_DEBUG_CARD_RENDER=<folder>: writes the card in both finishes, with and without a lyric, as PNGs.
    @MainActor static func renderSamples(to folder: URL) {
        let now = DemoSong.nowPlaying(position: 33, playing: true)
        let art = DemoSong.cover(side: 400)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let earphones = renderEarphones(scale: 2)
        for finish in LockScreenFinish.allCases {
            for withLyric in [true, false] {
                let card = PlayerCard(now: now, art: art, earphones: earphones,
                                      lyric: withLyric ? "We were dancing in the rain in Lisbon" : nil,
                                      nextLyric: withLyric ? "Counting all the stars we know" : nil, lineID: 3,
                                      finish: finish, level: 0.55, outputName: "Headphones", settable: true,
                                      setVolume: { _ in }, previous: {}, playPause: {}, next: {})
                let view = card.canvas.background(LinearGradient(colors: [Color(red: 0.2, green: 0.3, blue: 0.45),
                                                                          Color(red: 0.55, green: 0.45, blue: 0.5)],
                                                                 startPoint: .top, endPoint: .bottom))
                let r = ImageRenderer(content: view)
                r.scale = 2
                guard let cg = r.cgImage,
                      let png = NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:]) else { continue }
                try? png.write(to: folder.appendingPathComponent("card-\(finish.rawValue)-\(withLyric ? "lyric" : "title").png"))
            }
        }
    }
}
