import LytCore
import SwiftUI

/// The film style: the song shown by an old projector in a dark room. Two reels turn on top of it, the film running
/// off one and onto the other through the gate as the song goes, and its beam lights a screen. Each line is shown its
/// own way: a silent-film title card, a subtitle over a moving picture, or a big title for the hook. The cut from one
/// line to the next changes too: a fade, an iris, the frame slipping in the gate, or a hard splice that flashes. Gaps
/// run a countdown leader; a section's last line shows the cue dots a projectionist watches for before a reel change;
/// the screen flickers and weaves, with grain and the odd scratch, at 24 frames a second. Some sections, and the odd
/// line in the others, cut to a close-up of the film itself running past a light into its can, every frame a line.
struct SubtitleStyle: View {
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
    @State private var flash = false

    private var size: CGFloat { base * 0.8 }
    private let cream = Color(red: 0.97, green: 0.94, blue: 0.86)

    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    /// Whether this section's room is the mirror image: projector on the right, screen on the left.
    private var mirrored: Bool {
        guard lines.indices.contains(index) else { return false }
        let i = (0...index).last { !lines[$0].text.isEmpty } ?? index
        return (plan.section[i] + roll(0, 21, 2)) % 2 == 1
    }

    private var current: LyricLine? { lines.indices.contains(index) ? lines[index] : nil }
    private var singing: Bool { current.map { !$0.text.isEmpty } ?? false }
    private var length: Double { (lines.last?.t ?? 0) + 4 }

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let sw = min(w * 0.66, h * 0.8 * 1.37)
            let screen = CGRect(x: w * 0.97 - sw, y: (h - sw / 1.37) * 0.6, width: sw, height: sw / 1.37)
            let lens = CGPoint(x: min(w * 0.25, screen.minX - w * 0.05), y: min(h * 0.8, screen.maxY - h * 0.02))
            TimelineView(.animation(minimumInterval: 1 / 24)) { ctx in
                let now = ctx.date
                let t = heard.t + now.timeIntervalSince(heard.at)
                // some sections the projector stands on the other side of the room
                let flip = mirrored
                if stripShot {
                    strip(geo.size, t: t, now: now)
                        .transition(.opacity.animation(.easeInOut(duration: 0.6)))
                } else {
                ZStack(alignment: .topLeading) {
                    Color.black.opacity(0.55)
                    Canvas { c, _ in
                        beam(c, lens: lens, screen: screen, now: now)
                        projector(c, lens: lens, unit: min(w * 0.012, (lens.x - 24) / 22), t: t)
                    }
                    .scaleEffect(x: flip ? -1 : 1)
                    screenView(screen.size, t: t, now: now)
                        .frame(width: screen.width, height: screen.height)
                        .offset(x: flip ? w - screen.maxX : screen.minX, y: screen.minY)
                }
                .id(flip)
                .transition(.opacity.animation(.easeInOut(duration: 0.9)))
                }
            }
        }
        .padding(-48)
        .onAppear { mark() }
        .onChange(of: sung) { mark() }
        .onChange(of: index) {
            mark()
            if cut(index) == .splice {
                flash = true
                Task { try? await Task.sleep(for: .milliseconds(70)); flash = false }
            }
        }
    }

    private func mark() {
        guard let l = current else { return }
        let t = sung > 0 && sung <= l.words.count ? l.words[sung - 1].t : l.t
        heard = (Date(), t)
    }

    // MARK: - the strip

    /// Whether this moment is a close-up of the film itself running past, each frame a line: whole sections now and
    /// then, and in the projector's sections the odd line cut in as an insert.
    private var stripShot: Bool {
        guard lines.indices.contains(index) else { return false }
        if SectionLayout.pick(lines, index: index, salt: 55, of: 4) == 0 { return true }
        return singing && roll(index, 11, 5) == 0
    }

    /// Where the film is, in lines: the line being sung passes the middle halfway through it.
    private func position(_ t: Double) -> Double {
        guard !lines.isEmpty else { return 0 }
        guard let k = lines.indices.last(where: { lines[$0].t <= t }) else { return -0.5 }
        let end = k + 1 < lines.count ? lines[k + 1].t : lines[k].t + 4
        let frac = min(1, max(0, (t - lines[k].t) / max(0.1, end - lines[k].t)))
        return Double(k) + frac - 0.5
    }

    /// A close-up of the film running past a light: a strip bending away into its can, every frame a line of the
    /// song, the one being sung lit in the middle.
    private func strip(_ s: CGSize, t: Double, now: Date) -> some View {
        let fh = min(s.height * 0.5, s.width * 0.3)
        let fw = fh * 1.3
        let p = position(t)
        let lo = max(0, Int(p.rounded(.down)) - 5), hi = max(lo, min(lines.count - 1, Int(p) + 6))
        let flicker = 0.92 + Double(roll(Int(now.timeIntervalSinceReferenceDate * 24), 12, 8)) * 0.01
        let canX = s.width * 0.8
        return ZStack {
            Color.black.opacity(0.62)
            // the light the film runs past
            RadialGradient(colors: [Color(red: 1, green: 0.88, blue: 0.7).opacity(0.32 * flicker), .clear],
                           center: UnitPoint(x: 0.42, y: 0.52), startRadius: 0, endRadius: fw * 1.6)
            ZStack {
                ForEach(lo...hi, id: \.self) { i in
                    filmFrame(i, w: fw, h: fh, t: t)
                        .offset(x: (CGFloat(i) - CGFloat(p)) * fw)
                }
            }
            .frame(width: s.width, height: fh)
            .rotation3DEffect(.degrees(-30), axis: (x: 0, y: 1, z: 0), anchor: .center, perspective: 0.5)
            .rotation3DEffect(.degrees(7), axis: (x: 1, y: 0, z: 0), anchor: .center, perspective: 0.5)
            .offset(y: s.height * 0.04)
            // the strip runs into its can
            .mask(alignment: .leading) { Rectangle().frame(width: canX + fh * 0.1) }
            canister(height: fh * 1.2)
                .position(x: canX + fh * 0.18, y: s.height * 0.5 + s.height * 0.04)
            // soft fall-off at the near end
            LinearGradient(stops: [.init(color: .black.opacity(0.85), location: 0), .init(color: .clear, location: 0.22)],
                           startPoint: .leading, endPoint: .trailing)
                .allowsHitTesting(false)
        }
    }

    /// One frame of film: the sprocket holes above and below, a thin frame line, and the line's picture.
    private func filmFrame(_ i: Int, w: CGFloat, h: CGFloat, t: Double) -> some View {
        let band = h * 0.14
        let base = Color(red: 0.19, green: 0.12, blue: 0.08)
        let live = i == index
        return ZStack {
            base
            VStack(spacing: 0) {
                holes(w: w, band: band)
                ZStack {
                    if lines[i].text.isEmpty {
                        // leader: a circle and a number
                        Color(white: 0.4)
                        Circle().stroke(Color.white.opacity(0.85), lineWidth: 1.5).padding(h * 0.08)
                        Text("\(max(2, 9 - roll(i, 13, 7)))")
                            .font(.system(size: h * 0.32, weight: .bold, design: .serif))
                            .foregroundStyle(Color.black.opacity(0.7))
                    } else {
                        frameScene(i, t: t)
                        words(i, size: h * 0.105, design: card(i) == .subtitle ? .default : .serif,
                              color: card(i) == .subtitle ? Color(red: 1, green: 0.95, blue: 0.66) : nil, upper: card(i) == .title)
                            .shadow(color: .black, radius: 1)
                            .padding(.horizontal, w * 0.08)
                            .frame(maxHeight: .infinity, alignment: card(i) == .subtitle ? .bottom : .center)
                            .padding(.bottom, card(i) == .subtitle ? h * 0.06 : 0)
                    }
                }
                .frame(width: w * 0.9, height: h - band * 2)
                .clipShape(RoundedRectangle(cornerRadius: h * 0.015))
                .brightness(live ? 0.06 : -0.12)
                holes(w: w, band: band)
            }
            // the line between frames
            Rectangle().fill(Color.black.opacity(0.85)).frame(width: w * 0.04).frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: w, height: h)
        .pickable(i, live ? onPick : nil)
    }

    /// A frame's picture: the line's own scene in the cover's colours, or a title card's black.
    @ViewBuilder private func frameScene(_ i: Int, t: Double) -> some View {
        switch card(i) {
        case .intertitle:
            ZStack {
                Color.black
                Rectangle().strokeBorder(cream.opacity(0.6), lineWidth: 1).padding(6)
            }
        case .subtitle, .title:
            let a = Double(roll(i, 14, 100)) / 100
            ZStack {
                LinearGradient(colors: [Color(rgb: colors.secondary).opacity(0.75), Color(rgb: colors.highlight).opacity(0.55)],
                               startPoint: UnitPoint(x: a, y: 0), endPoint: UnitPoint(x: 1 - a, y: 1))
                // a horizon and a low sun, different on each frame
                GeometryReader { g in
                    Circle().fill(Color(red: 1, green: 0.85, blue: 0.6).opacity(0.7))
                        .frame(width: g.size.height * 0.3)
                        .position(x: g.size.width * (0.2 + 0.6 * a), y: g.size.height * 0.55)
                        .blur(radius: 3)
                    Rectangle().fill(Color.black.opacity(0.45))
                        .frame(height: g.size.height * (0.3 + 0.15 * (1 - a)))
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
            .saturation(0.7)
        }
    }

    private func holes(w: CGFloat, band: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<5, id: \.self) { _ in
                RoundedRectangle(cornerRadius: band * 0.18)
                    .fill(Color(red: 1, green: 0.95, blue: 0.86).opacity(0.85))
                    .frame(width: band * 0.62, height: band * 0.5)
                    .frame(maxWidth: .infinity)
            }
        }
        .frame(width: w, height: band)
    }

    /// The film's can: a short dark cylinder with a coloured band, our own.
    private func canister(height h: CGFloat) -> some View {
        let w = h * 0.36
        let band = Color(rgb: colors.highlight.mix(RGB(0.1, 0.08, 0.06), 0.45))
        return ZStack {
            RoundedRectangle(cornerRadius: w * 0.12)
                .fill(LinearGradient(colors: [Color(white: 0.05), Color(white: 0.2), Color(white: 0.04)], startPoint: .leading, endPoint: .trailing))
            RoundedRectangle(cornerRadius: w * 0.05)
                .fill(LinearGradient(colors: [band.opacity(0.35), band, band.opacity(0.3)], startPoint: .leading, endPoint: .trailing))
                .padding(.vertical, h * 0.3)
                .padding(.horizontal, w * 0.04)
            Ellipse().fill(Color(white: 0.12)).frame(height: w * 0.32).frame(maxHeight: .infinity, alignment: .top).offset(y: -w * 0.1)
            Capsule().fill(Color(white: 0.08)).frame(width: w * 0.36, height: h * 0.1).frame(maxHeight: .infinity, alignment: .top).offset(y: -h * 0.08)
        }
        .frame(width: w, height: h)
        .shadow(color: .black.opacity(0.6), radius: h * 0.06, x: h * 0.03)
    }

    // MARK: - choices

    private func roll(_ seed: Int, _ salt: UInt64, _ n: Int) -> Int {
        var x = UInt64(bitPattern: Int64(seed)) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
        x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
        return Int(x % UInt64(max(1, n)))
    }

    private enum Card { case intertitle, subtitle, title }
    private enum Cut: Int { case fade, iris, slip, splice }

    private func card(_ i: Int) -> Card {
        if plan.repeated[i] { return roll(i, 1, 2) == 0 ? .title : .subtitle }
        return [.intertitle, .subtitle, .intertitle][roll(i, 2, 3)]
    }

    private func cut(_ i: Int) -> Cut { Cut(rawValue: roll(i, 3, 4))! }

    private func transition(_ i: Int) -> AnyTransition {
        switch cut(i) {
        case .fade: .opacity
        case .iris: .modifier(active: Iris(open: 0.001), identity: Iris(open: 1))
        case .slip: .asymmetric(insertion: .move(edge: .bottom), removal: .move(edge: .top))
        case .splice: .identity
        }
    }

    private func animation(_ i: Int) -> Animation? {
        switch cut(i) {
        case .fade: .easeInOut(duration: 0.45)
        case .iris: .easeInOut(duration: 0.6)
        case .slip: .easeIn(duration: 0.16)
        case .splice: nil
        }
    }

    // MARK: - the screen

    private func screenView(_ s: CGSize, t: Double, now: Date) -> some View {
        let frame = Int(now.timeIntervalSinceReferenceDate * 24)
        let weave = CGSize(width: CGFloat(roll(frame, 8, 5) - 2) * 0.35, height: CGFloat(roll(frame, 9, 5) - 2) * 0.5)
        return ZStack {
            Color(white: 0.05)
            Group {
                if singing {
                    shown(index, s: s, t: t)
                } else {
                    gap(s, t: t)
                }
            }
            .id(index)
            .transition(transition(index))
            .offset(weave)
            Canvas { c, size in grain(c, size, frame: frame) }
                .allowsHitTesting(false)
            RadialGradient(colors: [.clear, .black.opacity(0.55)], center: .center, startRadius: s.width * 0.3, endRadius: s.width * 0.75)
                .allowsHitTesting(false)
            Color.black.opacity(0.03 + Double(roll(frame, 10, 6)) * 0.012)
                .allowsHitTesting(false)
            cue(s, t: t)
            Color.white.opacity(flash ? 0.85 : 0).allowsHitTesting(false)
        }
        .animation(animation(index), value: index)
        .clipShape(Rectangle())
        .shadow(color: cream.opacity(0.12), radius: 30)
    }

    private func shown(_ i: Int, s: CGSize, t: Double) -> some View {
        Group {
            switch card(i) {
            case .intertitle:
                ZStack {
                    Color.black
                    RoundedRectangle(cornerRadius: size * 0.25).strokeBorder(cream.opacity(0.75), lineWidth: 1.5).padding(s.width * 0.05)
                    RoundedRectangle(cornerRadius: size * 0.15).strokeBorder(cream.opacity(0.35), lineWidth: 0.8).padding(s.width * 0.068)
                    VStack {
                        Text("◆").foregroundStyle(cream.opacity(0.7))
                        Spacer()
                        Text("◆").foregroundStyle(cream.opacity(0.7))
                    }
                    .font(.system(size: size * 0.35))
                    .padding(.vertical, s.width * 0.04)
                    words(i, size: size * 1.05, design: .serif)
                        .padding(.horizontal, s.width * 0.13)
                }
            case .subtitle:
                ZStack(alignment: .bottom) {
                    picture(t: t)
                    words(i, size: size * 0.8, design: .default, color: Color(red: 1, green: 0.95, blue: 0.66))
                        .shadow(color: .black, radius: 1.2, y: 1)
                        .shadow(color: .black.opacity(0.7), radius: size * 0.25)
                        .padding(.horizontal, s.width * 0.08)
                        .padding(.bottom, s.height * 0.08)
                }
            case .title:
                ZStack {
                    picture(t: t).opacity(0.35)
                    words(i, size: size * 1.25, design: .serif, upper: true)
                        .tracking(size * 0.12)
                        .padding(.horizontal, s.width * 0.08)
                }
            }
        }
        .pickable(i, onPick)
    }

    /// The line's words, the ones sung so far in full.
    private func words(_ i: Int, size: CGFloat, design: Font.Design, color: Color? = nil, upper: Bool = false) -> some View {
        let l = lines[i]
        let list = (l.words.isEmpty ? [l.text] : l.words.map(\.text)).map { $0.trimmingCharacters(in: .whitespaces) }
        let lit = i == index ? min(sung, list.count) : list.count
        let c = color ?? cream
        return list.enumerated().reduce(Text("")) { text, w in
            text + Text((w.offset == 0 ? "" : " ") + (upper ? w.element.uppercased() : w.element)).foregroundColor(c.opacity(w.offset < lit ? 1 : 0.35))
        }
        .font(.system(size: size, weight: design == .serif ? .regular : .medium, design: design))
        .multilineTextAlignment(.center)
        .lineLimit(3)
        .minimumScaleFactor(0.6)
    }

    /// A picture behind a subtitle: soft shapes in the cover's colours, drifting like a scene out of focus.
    private func picture(t: Double) -> some View {
        GeometryReader { g in
            ZStack {
                Color(rgb: colors.secondary).opacity(0.35)
                Circle().fill(Color(rgb: colors.highlight).opacity(0.7))
                    .frame(width: g.size.width * 0.6)
                    .offset(x: CGFloat(sin(t * 0.21)) * g.size.width * 0.25, y: CGFloat(cos(t * 0.17)) * g.size.height * 0.15)
                Circle().fill(Color(rgb: colors.text).opacity(0.35))
                    .frame(width: g.size.width * 0.4)
                    .offset(x: CGFloat(cos(t * 0.13)) * g.size.width * 0.3, y: CGFloat(sin(t * 0.19)) * g.size.height * 0.2)
            }
            .blur(radius: g.size.width * 0.08)
            .frame(width: g.size.width, height: g.size.height)
            .clipped()
        }
        .saturation(0.6)
    }

    /// A gap: a countdown leader to the next line, or the end card after the last.
    private func gap(_ s: CGSize, t: Double) -> some View {
        let next = lines.indices.first { $0 > index && !lines[$0].text.isEmpty }
        return Group {
            if let n = next {
                let left = lines[n].t - t
                let d = s.height * 0.62
                let count = max(2, min(9, Int(ceil(left))))
                let sweep = left - floor(left)
                ZStack {
                    Color(white: 0.42)
                    Path { p in
                        p.move(to: CGPoint(x: s.width / 2, y: 0)); p.addLine(to: CGPoint(x: s.width / 2, y: s.height))
                        p.move(to: CGPoint(x: 0, y: s.height / 2)); p.addLine(to: CGPoint(x: s.width, y: s.height / 2))
                    }
                    .stroke(Color.black.opacity(0.5), lineWidth: 1.2)
                    Path { p in
                        p.move(to: CGPoint(x: s.width / 2, y: s.height / 2))
                        p.addArc(center: CGPoint(x: s.width / 2, y: s.height / 2), radius: s.width,
                                 startAngle: .degrees(-90), endAngle: .degrees(-90 + 360 * (1 - sweep)), clockwise: false)
                    }
                    .fill(Color.black.opacity(0.22))
                    Circle().stroke(Color.white.opacity(0.9), lineWidth: 2.5).frame(width: d, height: d)
                    Circle().stroke(Color.white.opacity(0.9), lineWidth: 1.5).frame(width: d * 0.84, height: d * 0.84)
                    Text("\(count)")
                        .font(.system(size: d * 0.5, weight: .bold, design: .serif))
                        .foregroundStyle(Color.black.opacity(0.75))
                }
                .opacity(left > 9.5 ? 0.35 : 1)
            } else {
                ZStack {
                    Color.black
                    Text("The End")
                        .font(.system(size: size * 1.4, design: .serif).italic())
                        .foregroundStyle(cream)
                }
            }
        }
    }

    /// The cue dots at the top right: twice, near the end of a section's last line, as before a reel change.
    @ViewBuilder private func cue(_ s: CGSize, t: Double) -> some View {
        if singing, isLastOfSection(index) {
            let end = index + 1 < lines.count ? lines[index + 1].t : lines[index].t + 4
            let left = end - t
            let on = (left < 1.3 && left > 1.05) || (left < 0.45 && left > 0.2)
            Circle()
                .fill(RadialGradient(colors: [Color.white.opacity(0.9), Color.white.opacity(0)], center: .center, startRadius: 0, endRadius: s.width * 0.022))
                .frame(width: s.width * 0.045, height: s.width * 0.045)
                .opacity(on ? 1 : 0)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(s.width * 0.05)
        }
    }

    private func isLastOfSection(_ i: Int) -> Bool {
        let next = lines.indices.first { $0 > i && !lines[$0].text.isEmpty }
        guard let n = next else { return true }
        return n > i + 1 || plan.section[n] != plan.section[i]
    }

    private func grain(_ c: GraphicsContext, _ s: CGSize, frame: Int) {
        for k in 0..<140 {
            let x = CGFloat(roll(frame * 1000 + k, 11, 10_000)) / 10_000 * s.width
            let y = CGFloat(roll(frame * 1000 + k, 12, 10_000)) / 10_000 * s.height
            let light = k % 2 == 0
            c.fill(Path(CGRect(x: x, y: y, width: 1.4, height: 1.4)), with: .color((light ? Color.white : Color.black).opacity(0.13)))
        }
        if roll(frame, 13, 7) == 0 {
            let x = CGFloat(roll(frame, 14, 1000)) / 1000 * s.width
            c.fill(Path(CGRect(x: x, y: 0, width: 0.8, height: s.height)), with: .color(Color.white.opacity(0.16)))
        }
        if roll(frame, 15, 19) == 0 {
            let x = CGFloat(roll(frame, 16, 1000)) / 1000 * s.width, y = CGFloat(roll(frame, 17, 1000)) / 1000 * s.height
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 3, height: 2.5)), with: .color(Color.black.opacity(0.5)))
        }
    }

    // MARK: - the projector

    private func beam(_ c: GraphicsContext, lens: CGPoint, screen: CGRect, now: Date) {
        var cone = Path()
        cone.move(to: lens)
        cone.addLine(to: CGPoint(x: screen.minX, y: screen.minY))
        cone.addLine(to: CGPoint(x: screen.maxX, y: screen.minY))
        cone.addLine(to: CGPoint(x: screen.maxX, y: screen.maxY))
        cone.addLine(to: CGPoint(x: screen.minX, y: screen.maxY))
        cone.closeSubpath()
        let frame = Int(now.timeIntervalSinceReferenceDate * 24)
        let flicker = 0.85 + Double(roll(frame, 18, 10)) * 0.03
        c.fill(cone, with: .linearGradient(Gradient(colors: [cream.opacity(0.3 * flicker), cream.opacity(0.05 * flicker)]),
                                           startPoint: lens, endPoint: CGPoint(x: screen.minX, y: screen.midY)))
        // dust drifting in the light
        let tt = now.timeIntervalSinceReferenceDate
        for k in 0..<26 {
            let a = Double(roll(k, 19, 1000)) / 1000, b = Double(roll(k, 20, 1000)) / 1000
            let along = (a + tt * (0.01 + b * 0.02)).truncatingRemainder(dividingBy: 1)
            let target = CGPoint(x: screen.minX, y: screen.minY + screen.height * b)
            let x = lens.x + (target.x - lens.x) * along
            let y = lens.y + (target.y - lens.y) * along + CGFloat(sin(tt * 0.7 + Double(k))) * 6
            c.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.6, height: 1.6)), with: .color(cream.opacity(0.35 * (1 - along))))
        }
    }

    /// The projector from the side: body, lens, the two reels on their arms and the film between them. The front reel
    /// empties and the back one fills as the song plays.
    private func projector(_ c: GraphicsContext, lens: CGPoint, unit u: CGFloat, t: Double) {
        let body = CGRect(x: lens.x - 17 * u, y: lens.y - 5 * u, width: 14 * u, height: 10 * u)
        let feed = CGPoint(x: body.minX + 2 * u, y: body.minY - 8 * u)
        let take = CGPoint(x: body.maxX - 1 * u, y: body.minY - 8 * u)
        let r = 6.2 * u
        let done = max(0, min(1, t / max(1, length)))
        let metal = Color(white: 0.62)
        // arms
        for p in [feed, take] {
            var arm = Path()
            arm.move(to: CGPoint(x: p.x, y: p.y)); arm.addLine(to: CGPoint(x: p.x + (p == feed ? 3 : -3) * u, y: body.minY))
            c.stroke(arm, with: .color(Color(white: 0.3)), lineWidth: 0.9 * u)
        }
        // the film: off the feed reel, into the gate, out and up onto the take-up reel
        let gateIn = CGPoint(x: body.minX + 5 * u, y: body.minY + 1.5 * u)
        let gateOut = CGPoint(x: body.maxX - 4 * u, y: body.minY + 1.5 * u)
        var film = Path()
        film.move(to: CGPoint(x: feed.x + r * (0.35 + 0.6 * (1 - done)), y: feed.y))
        film.addLine(to: gateIn)
        film.move(to: gateOut)
        film.addLine(to: CGPoint(x: take.x - r * (0.35 + 0.6 * done), y: take.y))
        c.stroke(film, with: .color(Color(red: 0.25, green: 0.17, blue: 0.1)), lineWidth: 0.9 * u)
        c.stroke(film, with: .color(Color(white: 0.75).opacity(0.5)),
                 style: StrokeStyle(lineWidth: 0.35 * u, dash: [0.4 * u, 0.5 * u], dashPhase: -CGFloat(t) * 6 * u))
        // body and lens
        c.fill(Path(roundedRect: body, cornerRadius: 1.6 * u), with: .color(Color(white: 0.17)))
        c.stroke(Path(roundedRect: body, cornerRadius: 1.6 * u), with: .color(Color.white.opacity(0.12)), lineWidth: 0.25 * u)
        c.fill(Path(roundedRect: CGRect(x: body.minX + 1.5 * u, y: body.maxY - 3 * u, width: 6 * u, height: 1.2 * u), cornerRadius: 0.3 * u),
               with: .color(Color(white: 0.24)))
        c.fill(Path(roundedRect: CGRect(x: body.maxX, y: lens.y - 1.8 * u, width: lens.x - body.maxX, height: 3.6 * u), cornerRadius: 0.4 * u),
               with: .color(Color(white: 0.3)))
        c.fill(Path(ellipseIn: CGRect(x: lens.x - 0.9 * u, y: lens.y - 1.8 * u, width: 1.8 * u, height: 3.6 * u)), with: .color(cream.opacity(0.9)))
        // reels
        for (p, wound) in [(feed, 1 - done), (take, done)] {
            c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(Color(white: 0.08)))
            let fr = r * (0.3 + 0.62 * wound)
            c.fill(Path(ellipseIn: CGRect(x: p.x - fr, y: p.y - fr, width: 2 * fr, height: 2 * fr)), with: .color(Color(red: 0.2, green: 0.14, blue: 0.09)))
            let turn = t * 2.4 * (p == feed ? 1 : 0.8)
            for k in 0..<3 {
                let a = turn + Double(k) * 2 * .pi / 3
                let hole = CGPoint(x: p.x + CGFloat(cos(a)) * r * 0.62, y: p.y + CGFloat(sin(a)) * r * 0.62)
                c.fill(Path(ellipseIn: CGRect(x: hole.x - r * 0.22, y: hole.y - r * 0.22, width: r * 0.44, height: r * 0.44)),
                       with: .color(Color.black.opacity(0.75)))
                var spoke = Path()
                spoke.move(to: p)
                spoke.addLine(to: CGPoint(x: p.x + CGFloat(cos(a + .pi / 3)) * r, y: p.y + CGFloat(sin(a + .pi / 3)) * r))
                c.stroke(spoke, with: .color(metal.opacity(0.55)), lineWidth: 0.4 * u)
            }
            c.stroke(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)), with: .color(metal.opacity(0.8)), lineWidth: 0.4 * u)
            c.fill(Path(ellipseIn: CGRect(x: p.x - 0.8 * u, y: p.y - 0.8 * u, width: 1.6 * u, height: 1.6 * u)), with: .color(metal))
        }
    }
}

/// An iris: the picture seen through a circle that opens from the middle.
private struct Iris: ViewModifier {
    let open: CGFloat
    func body(content: Content) -> some View {
        content.mask {
            GeometryReader { g in
                let d = hypot(g.size.width, g.size.height) * open
                Circle().frame(width: d, height: d).position(x: g.size.width / 2, y: g.size.height / 2)
            }
        }
    }
}
