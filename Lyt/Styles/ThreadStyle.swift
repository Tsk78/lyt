import AppKit
import LytCore
import SwiftUI

/// The message-thread style: the song as a chat. Verses come in grey bubbles on the left, the hook answers in
/// blue on the right. Each bubble is sized for its whole line before the words fill it; words arrive one at a
/// time (big, blurred and low, then settling). Older lines step back and fade under a mask at the top.
/// Everything moves with transforms, opacity and blur, and it only redraws when the next word is due.
struct ThreadStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung (live mode: the timing pin).
    var onPick: ((Int) -> Void)? = nil
    /// Live or browsing; nil keeps the thread live only (previews, renders).
    var scroll: ThreadScroll? = nil
    /// A line was clicked while browsing: play the song from it.
    var onSeek: ((Int) -> Void)? = nil
    /// React to what's sung: an emoji after the word ("break my heart 💔"). It only moves live, never while browsing.
    var reactions = true
    /// Renders only: freeze the current line's emoji at this moment of their motion (0...1).
    var reactionFrame: Double? = nil

    /// Worked out once per song, not on every word.
    @MainActor private static var cached: (lines: [LyricLine], plan: ThreadPlan)?
    private var plan: ThreadPlan {
        if let c = Self.cached, c.lines == lines { return c.plan }
        let p = ThreadPlan(lines: lines)
        Self.cached = (lines, p)
        return p
    }

    /// The reactions, worked out once per song. LYT_DEBUG_REACTION=<kind> puts that kind after every line.
    @MainActor private static var cachedReactions: (lines: [LyricLine], plan: ReactionPlan)?
    private static let debugReaction = ProcessInfo.processInfo.environment["LYT_DEBUG_REACTION"].flatMap(ReactionKind.init(rawValue:))
    private var reactionPlan: ReactionPlan {
        if let c = Self.cachedReactions, c.lines == lines { return c.plan }
        let p = ReactionPlan(lines: lines, forcing: Self.debugReaction)
        Self.cachedReactions = (lines, p)
        return p
    }
    /// The emoji on a line, by the word they follow.
    private func emoji(_ i: Int) -> [Int: ReactionKind] {
        guard reactions else { return [:] }
        return Dictionary(reactionPlan.at(line: i).map { ($0.word, $0.kind) }, uniquingKeysWith: { a, _ in a })
    }

    /// Which lines are location cards, and their places (worked out with the map style's place finder).
    @MainActor private static var cachedCards: (lines: [LyricLine], full: Bool, cards: [Bool], map: MapPlan)?
    private var cards: (cards: [Bool], map: MapPlan) {
        _ = refresh
        let full = MapStyle.fullReady
        if let c = Self.cachedCards, c.full == full, c.lines == lines { return (c.cards, c.map) }
        let map = MapStyle.plan(for: lines)
        let cards = map.cards(lines: lines, thread: plan)
        Self.cachedCards = (lines, full, cards, map)
        return (cards, map)
    }
    /// Bumped when the full place list is ready, so cards are worked out again.
    @State private var refresh = 0

    /// Our own pair, near the platform look without copying it.
    static let grey = RGB(0.17, 0.17, 0.185)
    static let blue = RGB(0.09, 0.47, 0.96)

    private var size: CGFloat { base * 0.55 }
    /// How many bubbles stay on screen behind the current one.
    private let keep = 9
    private var browsing: Bool { scroll?.browsing == true }
    /// The line the pointer is on while browsing, for the "Play from here" hint.
    @State private var hovered: Int?

    var body: some View {
        GeometryReader { geo in
            let column = geo.size.width * 0.78
            ZStack(alignment: .top) {
                if browsing {
                    browse(column: column, size: geo.size).transition(.opacity)
                    backToLive
                        .position(x: geo.size.width / 2, y: geo.size.height * 0.72 + size * 1.3)
                        .transition(.opacity.combined(with: .offset(y: size * 0.4)))
                } else {
                    live(column: column, size: geo.size).transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.25), value: browsing)
        }
        .background { if let scroll { ScrollCatcher(onScroll: scroll.handle) } }
        .task { if await MapStyle.loadFull() { refresh += 1 } }
        // only while browsing: back to live after a quiet spell
        .task(id: browsing) {
            guard browsing else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                scroll?.tick()
            }
        }
        .onChange(of: browsing) { if !browsing, hovered != nil { hovered = nil; NSCursor.pop() } }
        .onDisappear { scroll?.backToLive() }
    }

    /// Live: the current line at the bottom, older bubbles fading up under the mask.
    private func live(column: CGFloat, size area: CGSize) -> some View {
        let shown = shown
        return VStack(spacing: 0) {
            ForEach(Array(shown.enumerated()), id: \.element) { k, i in
                row(i, column: column)
                    .padding(.top, k == 0 ? 0 : gap(i, after: shown[k - 1]))
                    .transition(.asymmetric(
                        insertion: .opacity.combined(with: .scale(scale: 0.92, anchor: plan.side[i] == .right ? .bottomTrailing : .bottomLeading)),
                        removal: .opacity))
            }
        }
        .frame(width: column)
        .frame(width: area.width * 0.96, height: area.height * 0.72, alignment: .bottom)
        .frame(width: area.width, height: area.height, alignment: .top)
        .keyframeAnimator(initialValue: 0.0, trigger: index >= 0 && index < plan.section.count ? plan.section[index] : -1) { v, blur in
            v.blur(radius: blur).offset(y: -blur * 1.5)
        } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(0, duration: 0.01)
                CubicKeyframe(size * 0.22, duration: 0.09)
                CubicKeyframe(0, duration: 0.2)
            }
        }
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.34)],
                             startPoint: .top, endPoint: .bottom))
        .animation(.spring(duration: 0.45, bounce: 0.12), value: index)
    }

    /// Browsing: the whole song as one scrollable thread. Sung lines as they were, lines still to come faint, the
    /// line being sung marked "Now". Opens with the current line where live mode had it, at the bottom.
    private func browse(column: CGFloat, size area: CGSize) -> some View {
        let all = everyLine
        let height = area.height * 0.72
        return ScrollViewReader { proxy in
            ScrollView(.vertical) {
                LazyVStack(spacing: 0) {
                    ForEach(Array(all.enumerated()), id: \.element) { k, i in
                        row(i, column: column)
                            .padding(.top, k == 0 ? 0 : gap(i, after: all[k - 1]))
                            .opacity(i > index && i < cards.cards.count && cards.cards[i] ? 0.4 : 1)
                            .id(i)
                    }
                }
                .frame(width: column)
                .padding(.top, height * 0.45)
                .padding(.bottom, size * 0.5)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.never)
            .onAppear {
                // a lazy list guesses the heights of rows it hasn't drawn, so one jump can land short: jump a few
                // times as rows get measured (the opening scroll is held back meanwhile, see ThreadScroll.settle)
                let target = max(index, all.first ?? 0)
                for delay in [0, 0.03, 0.08, ThreadScroll.settle - 0.02] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { proxy.scrollTo(target, anchor: .bottom) }
                }
            }
        }
        .frame(width: area.width * 0.96, height: height)
        .frame(width: area.width, height: area.height, alignment: .top)
        .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.16)],
                             startPoint: .top, endPoint: .bottom))
    }

    /// Our pill: a soft capsule with the "now" dot that live mode follows.
    private var backToLive: some View {
        Button { scroll?.backToLive() } label: {
            HStack(spacing: 7) {
                Circle().fill(Color(rgb: Self.blue)).frame(width: 7, height: 7)
                Text("Back to live").font(.system(size: 13, weight: .semibold))
                Image(systemName: "arrow.down").font(.system(size: 11, weight: .bold)).opacity(0.7)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 14).frame(height: 30)
            .background(Capsule().fill(.ultraThinMaterial))
            .overlay(Capsule().stroke(.white.opacity(0.14), lineWidth: 1))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help("Follow the song again (Esc)")
    }

    /// The current line and the sung lines before it (a gap only while it's the current one).
    private var shown: [Int] {
        guard plan.side.count == lines.count, !lines.isEmpty else { return [] }
        guard index >= 0 else { return [] }
        var out: [Int] = []
        var i = min(index, lines.count - 1)
        while i >= 0, out.count < keep {
            if !lines[i].text.isEmpty || i == index { out.append(i) }
            i -= 1
        }
        return out.reversed()
    }

    /// Every line with words, and the current one even if it's a gap.
    private var everyLine: [Int] {
        guard plan.side.count == lines.count else { return [] }
        return lines.indices.filter { !lines[$0].text.isEmpty || $0 == index }
    }

    private func gap(_ i: Int, after prev: Int) -> CGFloat {
        if plan.opensBlock[i] { return size * 0.9 }
        return plan.side[prev] == plan.side[i] ? size * 0.16 : size * 0.7
    }

    @ViewBuilder
    private func row(_ i: Int, column: CGFloat) -> some View {
        let side = plan.side[i]
        VStack(spacing: size * 0.45) {
            if plan.opensBlock[i] { header(i) }
            HStack(spacing: 0) {
                if side == .right { Spacer(minLength: column * 0.22) }
                if lines[i].text.isEmpty { typing(side).overlay(alignment: side == .right ? .leading : .trailing) { beside(i, side: side) } }
                else if i < cards.cards.count, cards.cards[i] { clickable(card(i, side: side, column: column), i, side: side) }
                else { clickable(bubble(i, side: side), i, side: side) }
                if side == .left { Spacer(minLength: column * 0.22) }
            }
        }
    }

    /// Live: a click pins the timing. Browsing: a click plays from the line. Never both.
    @ViewBuilder
    private func clickable(_ v: some View, _ i: Int, side: ThreadSide) -> some View {
        if browsing, let onSeek {
            v.contentShape(Rectangle())
                .onTapGesture { onSeek(i) }
                .onHover { inside in
                    if inside {
                        if hovered == nil { NSCursor.pointingHand.push() }
                        hovered = i
                        scroll?.touch()
                    } else if hovered == i {
                        hovered = nil
                        NSCursor.pop()
                    }
                }
                .help("Play from here")
                .overlay(alignment: side == .right ? .leading : .trailing) { beside(i, side: side) }
        } else {
            v.pickable(i, onPick)
        }
    }

    /// A zero-width anchor on the bubble's edge, with the receipt hanging off it into the open side.
    private func beside(_ i: Int, side: ThreadSide) -> some View {
        Color.clear.frame(width: 0, height: 0)
            .overlay(alignment: side == .right ? .trailing : .leading) {
                receipt(i, side: side)
                    .padding(side == .right ? .trailing : .leading, size * 0.4)
            }
    }

    /// Beside a bubble while browsing, on its open side: "Now" on the line being sung, "Play from here" under the pointer.
    @ViewBuilder
    private func receipt(_ i: Int, side: ThreadSide) -> some View {
        if browsing, hovered == i || i == index {
            let play = hovered == i && !lines[i].text.isEmpty
            HStack(spacing: 5) {
                if play { Image(systemName: "play.fill").font(.system(size: max(8, size * 0.26))) }
                else { Circle().fill(Color(rgb: Self.blue)).frame(width: 6, height: 6) }
                Text(play ? "Play from here" : "Now").font(.system(size: max(10, size * 0.32), weight: .semibold))
            }
            .foregroundStyle(.white.opacity(play ? 0.9 : 0.7))
            .fixedSize()
            .allowsHitTesting(false)
        }
    }

    /// "Today 9:41 PM": the clock time the line came in, counted back from the line being sung now.
    private func header(_ i: Int) -> some View {
        let now = index >= 0 && index < lines.count ? lines[index].t : 0
        let when = Date().addingTimeInterval(lines[i].t - now)
        return (Text("Today ").fontWeight(.semibold) + Text(when, format: .dateTime.hour().minute()))
            .font(.system(size: max(11, size * 0.4)))
            .foregroundStyle(Color(rgb: colors.secondary))
            .frame(maxWidth: .infinity)
    }

    private func words(_ i: Int) -> [LyricWord] {
        lines[i].words.isEmpty ? [LyricWord(t: lines[i].t, text: lines[i].text)] : lines[i].words
    }
    private func filled(_ i: Int) -> Int { i == index ? min(sung, words(i).count) : words(i).count }
    private func fill(_ i: Int, _ side: ThreadSide) -> RGB {
        side == .right ? (i < index ? Self.blue.mix(Self.grey, 0.45) : Self.blue) : Self.grey
    }

    /// The line's words, each arriving big, blurred and low, then settling; a word that calls for a reaction
    /// brings its emoji along right after it.
    private func flow(_ i: Int, weight: Font.Weight? = nil) -> some View {
        let current = i == index, older = i < index
        let filled = filled(i)
        let emoji = emoji(i)
        return FlowLeft(spacing: size * 0.24, lineSpacing: size * 0.08) {
            ForEach(Array(words(i).enumerated()), id: \.offset) { j, w in
                let shownWord = j < filled
                HStack(alignment: .firstTextBaseline, spacing: size * 0.16) {
                    Text(w.text.trimmingCharacters(in: .whitespaces))
                        .font(Self.type(font, size: size))
                        .fontWeight(weight)
                        .foregroundStyle(.white.opacity(older ? 0.62 : 1))
                        .opacity(shownWord ? 1 : 0)
                        .scaleEffect(shownWord ? 1 : 1.35, anchor: .bottomLeading)
                        .blur(radius: shownWord ? 0 : size * 0.18)
                        .offset(y: shownWord ? 0 : size * 0.22)
                        .animation(current ? .easeOut(duration: 0.18) : nil, value: filled)
                    if let kind = emoji[j] {
                        InlineReaction(kind: kind, size: size, shown: shownWord, live: current && !browsing,
                                       frame: current ? reactionFrame : nil)
                            .opacity(older ? 0.75 : 1)
                    }
                }
            }
        }
    }

    private func bubble(_ i: Int, side: ThreadSide) -> some View {
        let current = i == index
        // browsing: lines still to come are drafts, an outline with faint words, not yet sent
        let draft = browsing && i > index
        let words = words(i)
        let filled = filled(i)
        let tail = plan.endsRun[i] || current
        let older = i < index
        let fill = fill(i, side)
        let r = size * 0.82
        return flow(i)
        .padding(.horizontal, size * 0.55)
        .padding(.vertical, size * 0.32)
        .opacity(draft ? 0.42 : 1)
        .background {
            let shape = BubbleShape(radius: r, tail: tail ? side : nil)
            if draft { shape.stroke(Color(rgb: fill.mix(RGB(1, 1, 1), 0.25)).opacity(0.55), lineWidth: 1.2) }
            else { shape.fill(Color(rgb: fill)) }
        }
        .overlay {
            // a faint outline, a little bigger than the bubble, that closes in as the line fills
            if current {
                let left = words.isEmpty ? 0 : 1 - CGFloat(filled) / CGFloat(words.count)
                RoundedRectangle(cornerRadius: r + size * 0.2)
                    .stroke(.white.opacity(0.28 * left), lineWidth: 1)
                    .padding(-size * 0.2)
                    .scaleEffect(1 + 0.06 * left)
                    .animation(.easeOut(duration: 0.3), value: filled)
            }
        }
        .animation(.easeOut(duration: 0.4), value: older)
    }

    /// A location card: a dark 3D map of the place on top with our route drawing itself as the line is sung, the
    /// line in semibold below, then a row with the place. The map is MapKit's (its logo and legal link stay).
    private func card(_ i: Int, side: ThreadSide, column: CGFloat) -> some View {
        let current = i == index, older = i < index
        let place = cards.map.place[i], named = cards.map.named[i]
        let width = column * 0.7
        let r = size * 0.82
        let n = words(i).count
        let progress = current ? (n == 0 ? 0 : Double(filled(i)) / Double(n)) : (older ? 1 : 0)
        let shape = BubbleShape(radius: r, tail: plan.endsRun[i] || current ? side : nil)
        return VStack(alignment: side == .right ? .trailing : .leading, spacing: size * 0.18) {
            VStack(alignment: .leading, spacing: 0) {
                RouteMap(place: place, line: i, progress: progress, highlight: Self.blue.mix(RGB(1, 1, 1), 0.25), live: current)
                    .frame(width: width, height: width * 0.56)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: r, topTrailingRadius: r, style: .continuous))
                    .opacity(older ? 0.75 : 1)
                flow(i, weight: .semibold)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, size * 0.55)
                    .padding(.top, size * 0.36)
                    .padding(.bottom, size * 0.3)
                HStack(spacing: size * 0.32) {
                    Image(systemName: named ? "mappin.and.ellipse" : "location.north.line.fill")
                        .font(.system(size: size * 0.5, weight: .semibold))
                    Text(place.area.isEmpty || place.area == place.name ? place.name : "\(place.name), \(Self.shortArea(place))")
                        .font(.system(size: max(11, size * 0.5), weight: .medium))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
                .foregroundStyle(.white.opacity(0.62))
                .padding(.horizontal, size * 0.55)
                .padding(.bottom, size * 0.38)
            }
            .frame(width: width)
            .background(shape.fill(Color(rgb: fill(i, side))))
            if MapStyle.fromGeoNames(place, named: named) {
                Text("Place names: GeoNames, CC BY 4.0")
                    .font(.system(size: max(9, size * 0.3)))
                    .foregroundStyle(Color(rgb: colors.secondary).opacity(0.55))
                    .padding(.horizontal, size * 0.3)
            }
        }
        .animation(.easeOut(duration: 0.4), value: older)
    }

    /// One part of a place's area for the card's row: the city for a spot ("Shibuya Crossing, Tokyo"), the country
    /// for a city ("Hoshiārpur, India").
    static func shortArea(_ p: Place) -> String {
        let parts = p.area.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        guard let first = parts.first else { return p.area }
        return first == p.name ? parts.last ?? first : first
    }

    /// An instrumental gap: three dots breathing in a bubble on the side that comes next.
    private func typing(_ side: ThreadSide) -> some View {
        BreathingDots(color: RGB(0.62, 0.62, 0.66), size: size * 0.42)
            .padding(.horizontal, size * 0.5)
            .padding(.vertical, size * 0.42)
            .background(BubbleShape(radius: size * 0.82, tail: side).fill(Color(rgb: side == .right ? Self.blue : Self.grey)))
    }

    /// Chat text reads lighter than the big styles: the default font at medium weight, the others as chosen.
    static func type(_ f: LyricFont, size: CGFloat) -> Font {
        f == .system ? .system(size: size, weight: .medium) : LyricType.font(f, size: size)
    }
}

/// A rounded bubble with an optional tail curling out of the bottom corner on its side.
struct BubbleShape: Shape {
    var radius: CGFloat
    var tail: ThreadSide?

    func path(in rect: CGRect) -> Path {
        let r = min(radius, rect.height / 2, rect.width / 2)
        let p = Path(roundedRect: rect, cornerRadius: r, style: .continuous)
        guard let tail else { return p }
        // fills the bottom corner and flicks out past the side, ending where the straight side begins
        var t = Path()
        t.move(to: CGPoint(x: rect.maxX - r * 1.3, y: rect.maxY))
        t.addQuadCurve(to: CGPoint(x: rect.maxX + r * 0.36, y: rect.maxY + r * 0.02),
                       control: CGPoint(x: rect.maxX - r * 0.05, y: rect.maxY + r * 0.06))
        t.addQuadCurve(to: CGPoint(x: rect.maxX, y: rect.maxY - r * 0.98),
                       control: CGPoint(x: rect.maxX - r * 0.02, y: rect.maxY - r * 0.12))
        t.closeSubpath()
        if tail == .left {
            t = t.applying(CGAffineTransform(translationX: rect.minX + rect.maxX, y: 0).scaledBy(x: -1, y: 1))
        }
        return p.union(t)
    }
}

/// Lays words out left to right, wrapping like text, each row starting at the left. Sized for every word,
/// shown or not, so a bubble has its full width from the first word.
struct FlowLeft: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let w = rows.map(\.width).max() ?? 0
        let h = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: w, height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.minX
            for i in row.items {
                let s = subviews[i].sizeThatFits(.unspecified)
                subviews[i].place(at: CGPoint(x: x, y: y + row.height - s.height), proposal: .unspecified)
                x += s.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var items: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func rows(width: CGFloat, _ subviews: Subviews) -> [Row] {
        var rows: [Row] = [], row = Row()
        for (i, v) in subviews.enumerated() {
            let s = v.sizeThatFits(.unspecified)
            let add = row.items.isEmpty ? s.width : s.width + spacing
            if !row.items.isEmpty && row.width + add > width + 0.5 {
                rows.append(row); row = Row()
                row.items = [i]; row.width = s.width; row.height = s.height
            } else {
                row.items.append(i); row.width += add; row.height = max(row.height, s.height)
            }
        }
        if !row.items.isEmpty { rows.append(row) }
        return rows
    }
}

/// Live or browsing for the Thread style, kept by the lyrics window so the tap-along keys can check it. Only
/// `browsing` is watched; scroll positions are kept aside so scrolling doesn't redraw the window.
@MainActor
@Observable
final class ThreadScroll {
    private(set) var browsing = false
    @ObservationIgnored private var state = ThreadBrowse()
    private var clock: Double { ProcessInfo.processInfo.systemUptime }
    /// How long after opening the scroll gesture is held back, while the list finds the current line.
    static let settle = 0.16
    @ObservationIgnored private var settledAt: Double = 0

    /// A scroll over the thread. True means swallow it (it was the one that opened browsing).
    /// `atEnd`: the scroll view under the pointer already shows the end of the list.
    func handle(_ e: NSEvent, atEnd: Bool) -> Bool {
        let dy = e.scrollingDeltaY
        guard dy != 0 else { return false }
        // a fling's coast never switches into browsing, only a hand on the trackpad or wheel does
        if !browsing, !e.momentumPhase.isEmpty { return false }
        let was = browsing
        if was, clock < settledAt { return true }
        state.scrolled(dy > 0 ? .up : .down, atEnd: atEnd, at: clock)
        sync()
        if !was && browsing { settledAt = clock + Self.settle; return true }
        return false
    }

    func tick() { state.tick(at: clock); sync() }
    func touch() { state.touched(at: clock) }
    func backToLive() { state.backToLive(); sync() }
    func click(line: Int, lines: [LyricLine], nudge: Double, lead: Double) -> ThreadBrowse.Click {
        state.click(line: line, lines: lines, nudge: nudge, lead: lead)
    }

    private func sync() { if browsing != state.browsing { browsing = state.browsing } }
}

/// Hears scroll wheel and trackpad scrolls over the view it sits behind, without taking any clicks. A local event
/// monitor costs nothing until a scroll actually happens.
struct ScrollCatcher: NSViewRepresentable {
    /// The scroll, and whether the scroll view under it already shows the end of its content.
    let onScroll: @MainActor (NSEvent, Bool) -> Bool

    func makeNSView(context: Context) -> Catcher {
        let v = Catcher()
        v.onScroll = onScroll
        return v
    }
    func updateNSView(_ v: Catcher, context: Context) { v.onScroll = onScroll }
    static func dismantleNSView(_ v: Catcher, coordinator: ()) { v.stop() }

    final class Catcher: NSView {
        var onScroll: (@MainActor (NSEvent, Bool) -> Bool)?
        private var monitor: Any?

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            listenForDebugScrolls()
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                let swallow = MainActor.assumeIsolated { () -> Bool in
                    guard let self, let window = self.window, e.window === window,
                          self.bounds.contains(self.convert(e.locationInWindow, from: nil)) else { return false }
                    return self.onScroll?(e, self.atEnd(at: e.locationInWindow)) ?? false
                }
                return swallow ? nil : e
            }
        }

        /// Whether the scroll view at this point (in window coordinates) is scrolled to the bottom; false if none.
        private func scrollView(at point: NSPoint) -> NSScrollView? {
            var v = window?.contentView?.hitTest(point)
            while let u = v, !(u is NSScrollView) { v = u.superview }
            return v as? NSScrollView
        }

        private func atEnd(at point: NSPoint) -> Bool {
            guard let sv = scrollView(at: point), let doc = sv.documentView else { return false }
            let visible = sv.contentView.bounds
            return doc.isFlipped ? visible.maxY >= doc.frame.height - 4 : visible.minY <= 4
        }

        func stop() {
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
            if let debugObserver { DistributedNotificationCenter.default().removeObserver(debugObserver) }
            debugObserver = nil
        }

        /// LYT_DEBUG_SCROLL=1: a distributed notification "io.github.tsk78.lyt.debug.scroll" with object "dy,count"
        /// makes that many scroll events over this view and sends them through the app like real ones, for checks
        /// from a script that may not post input itself.
        private var debugObserver: Any?
        private func listenForDebugScrolls() {
            guard ProcessInfo.processInfo.environment["LYT_DEBUG_SCROLL"] != nil, debugObserver == nil else { return }
            debugObserver = DistributedNotificationCenter.default().addObserver(
                forName: Notification.Name("io.github.tsk78.lyt.debug.scroll"), object: nil, queue: .main) { [weak self] note in
                let parts = (note.object as? String ?? "").split(separator: ",").compactMap { Int32($0) }
                let dy = parts.first ?? 40, count = parts.count > 1 ? Int(parts[1]) : 6
                MainActor.assumeIsolated { self?.debugScroll(dy: dy, count: count) }
            }
        }

        private func debugScroll(dy: Int32, count: Int) {
            guard let window, let screen = window.screen else { return }
            let mid = window.convertPoint(toScreen: convert(NSPoint(x: bounds.midX, y: bounds.midY), to: nil))
            let global = CGPoint(x: mid.x, y: screen.frame.maxY - mid.y)
            for k in 0..<count {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.016 * Double(k)) {
                    guard let cg = CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: dy, wheel2: 0, wheel3: 0) else { return }
                    cg.location = global
                    cg.setIntegerValueField(CGEventField(rawValue: 91)!, value: Int64(window.windowNumber))
                    cg.setIntegerValueField(CGEventField(rawValue: 92)!, value: Int64(window.windowNumber))
                    // made events carry no window, so hand them over directly: to the thread first, as the
                    // monitor would, then to the scroll view under the middle of the thread
                    let mid = self.convert(NSPoint(x: self.bounds.midX, y: self.bounds.midY), to: nil)
                    guard let e = NSEvent(cgEvent: cg), self.onScroll?(e, self.atEnd(at: mid)) != true else { return }
                    self.scrollView(at: mid)?.scrollWheel(with: e)
                }
            }
        }
    }
}
