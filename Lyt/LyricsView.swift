import AppKit
import LytCore
import SwiftUI

/// The lyrics window: the moving cover, blurred and darkened, with the line being sung in the middle and
/// a top bar (size, font, style, lock screen, aesthetics) that steps aside while music plays.
struct LyricsView: View {
    @Bindable var settings: AppSettings
    let player: PlayerBridge
    let lyrics: LyricsService
    /// The Mac's sound, for the Memo style's waveform (only while something else is already listening).
    let audio: AudioTap

    @State private var controlsShown = true
    @State private var lastMove = Date()
    @State private var popover: Panel?
    /// The line being sung and how many of its words: changes only when the next word is due.
    @State private var cursor = (index: -1, sung: 0)
    @FocusState private var focused: Bool
    /// Live or browsing, for the Thread style.
    @State private var threadScroll = ThreadScroll()
    /// Browsing the thread: the tap-along keys rest, since the screen isn't following the song.
    private var browsingThread: Bool { look.style == .thread && threadScroll.browsing }
    /// The song being synced by keyboard, after the Sync button beside its timing note. Syncing is on only while that
    /// song plays: it goes off by itself on any other song and comes back when that one plays again (on repeat, say),
    /// until Done.
    @State private var syncSong: String?
    private var syncing: Bool { syncSong != nil && syncSong == player.now?.trackID && lyrics.timingNote != nil }
    /// The ↓ and ↑ keys re-time the lyrics only while syncing, and not while browsing the thread.
    private var keysSync: Bool { syncing && !browsingThread }

    enum Panel { case size, font, aesthetics }

    private var look: LyricPrefs { settings.prefs.lyrics }
    private var colors: LyricColors { look.colors(album: player.artColors) }

    var body: some View {
        ZStack {
            ArtworkView(image: player.art, moving: player.isPlaying)
            if look.blurCover { Rectangle().fill(.ultraThinMaterial) }
            Color.black.opacity(colors.dim)

            GeometryReader { geo in
                let base = min(max(geo.size.width * 0.05, 22), 80) * look.size
                stage(base: base)
                    .frame(width: geo.size.width, height: geo.size.height)
            }
            .padding(.horizontal, 48)

            VStack {
                topBar.opacity(controlsShown ? 1 : 0)
                Spacer()
                if let note = lyrics.timingNote {
                    timingBar(note)
                        .padding(.bottom, 14)
                }
            }
            .padding(.top, 10)
        }
        .ignoresSafeArea()
        .frame(minWidth: 560, minHeight: 380)
        .background(.black)
        .environment(\.colorScheme, .dark)
        .animation(.easeInOut(duration: 0.4), value: controlsShown)
        .onContinuousHover { _ in
            lastMove = Date()
            if !controlsShown { controlsShown = true }
        }
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.space) { player.send(.playPause); return .handled }
        .onKeyPress(.leftArrow) { player.send(.skip(seconds: -15)); return .handled }
        .onKeyPress(.rightArrow) { player.send(.skip(seconds: 15)); return .handled }
        // tap along: ↓ as each line starts, ↑ to take the last tap back
        .onKeyPress(.downArrow) {
            guard keysSync else { return .ignored }
            mark { lyrics.tapNext(at: $0) }
            return .handled
        }
        .onKeyPress(.upArrow) {
            guard keysSync else { return .ignored }
            mark { _ in lyrics.undoMark() }
            return .handled
        }
        .onKeyPress(.escape) {
            guard browsingThread else { return .ignored }
            threadScroll.backToLive()
            return .handled
        }
        .onChange(of: look.style) { threadScroll.backToLive() }
        .onChange(of: player.now?.trackID) { threadScroll.backToLive() }
        // a seek: the right line now, not at the next wake
        .onChange(of: player.lastSeek) { follow() }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(1))
                if Date().timeIntervalSince(lastMove) > 3, player.isPlaying, popover == nil, controlsShown {
                    controlsShown = false
                    NSCursor.setHiddenUntilMouseMoves(true)
                }
            }
        }
    }

    // MARK: - the lines

    @ViewBuilder
    private func stage(base: CGFloat) -> some View {
        switch lyrics.state {
        case .found:
            Group {
                switch look.style {
                case .focus: FocusStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .thread: ThreadStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo,
                                         scroll: threadScroll, onSeek: playFrom, reactions: look.reactions)
                case .wall: WallStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .fisheye: FisheyeStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .trace: TraceStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .constellation: ConstellationStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .code: CodeStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .notifications: NotificationStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .payments: PaymentStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .map: MapStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .rain: RainStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .ink: InkStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .subtitles: SubtitleStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .memo: MemoStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors,
                                      level: audio.hearing == .listening ? { [meter = audio.meter] in meter.level } : nil, onPick: seekTo)
                case .calendar: CalendarStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .departures: DepartureStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                case .autocomplete: AutocompleteStyle(lines: lyrics.lines, index: cursor.index, sung: cursor.sung, base: base, font: look.font, colors: colors, onPick: seekTo)
                }
            }
            .task(id: lyrics.lines) { await followWords() }
        case .loading: message("Looking for lyrics…", base: base)
        case .none: message("No lyrics for this song", base: base)
        case .failed(let why): message(why, base: base)
        case .idle: message("Play something in Spotify or Music.", base: base)
        }
    }

    /// The note on the timing, with the button that starts syncing by keyboard, or, while syncing, how to and Done.
    private func timingBar(_ note: String) -> some View {
        HStack(spacing: 10) {
            if syncing {
                Text("Syncing: press ↓ as each line starts, ↑ to take one back")
                    .foregroundStyle(.white.opacity(0.85))
                Button("Done") { syncSong = nil }
            } else {
                Text(note)
                    .foregroundStyle(.white.opacity(0.5))
                Button("Sync") { syncSong = player.now?.trackID; focused = true }
                    .help("Fix the timing with the keyboard")
            }
        }
        .font(.caption)
        .buttonStyle(.bordered)
        .controlSize(.small)
    }

    /// A line was clicked: play the song from just before it. Only the song moves; the lyrics' timing is left alone
    /// (timing is changed only with the ↓ and ↑ keys).
    private func seekTo(_ line: Int) {
        guard lyrics.lines.indices.contains(line), !lyrics.lines[line].text.trimmingCharacters(in: .whitespaces).isEmpty
        else { return }
        player.send(.seek(ThreadBrowse.seekTarget(lineTime: lyrics.lines[line].t, nudge: lyrics.nudge, lead: LyricsService.lead)))
        follow()
    }

    /// A line was clicked while browsing the thread: play the song from just before it, then follow it live again.
    private func playFrom(_ line: Int) {
        guard case .seek(let t) = threadScroll.click(line: line, lines: lyrics.lines, nudge: lyrics.nudge, lead: LyricsService.lead) else { return }
        player.send(.seek(t))
        threadScroll.backToLive()
        follow()
    }

    /// Changes the timing at the player's position now, and shows the result straight away.
    private func mark(_ change: (Double) -> Void) {
        guard let now = player.now, case .found = lyrics.state else { return }
        change(now.position(at: Date()))
        follow()
    }

    private func follow() {
        guard let now = player.now else { return }
        let c = lyrics.current(at: now.position(at: Date()))
        if c != cursor { cursor = c }
    }

    /// Wakes when the next word is due (and at least 4 times a second, to catch seeks and pauses).
    private func followWords() async {
        while !Task.isCancelled {
            let pos = player.now?.position(at: Date()) ?? 0
            let c = lyrics.current(at: pos)
            if c != cursor { cursor = c }
            let wait = lyrics.untilNextChange(at: pos) ?? 0.25
            try? await Task.sleep(for: .seconds(min(0.25, max(0.02, wait + 0.005))))
        }
    }

    private func message(_ s: String, base: CGFloat) -> some View {
        Text(s)
            .font(LyricType.font(look.font, size: base * 0.5))
            .foregroundStyle(.white.opacity(0.6))
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - top bar

    private var topBar: some View {
        HStack(spacing: 8) {
            barButton("Size", icon: "textformat.size") { toggle(.size) }
                .popover(isPresented: shown(.size), arrowEdge: .bottom) { sizePanel }
            barButton("Font", icon: "textformat") { toggle(.font) }
                .popover(isPresented: shown(.font), arrowEdge: .bottom) { fontPanel }

            HStack(spacing: 2) {
                Button { settings.prefs.lyrics.style = look.style.step(-1) } label: { Image(systemName: "chevron.left").frame(width: 26, height: 30).contentShape(Rectangle()) }
                    .help("Previous style")
                    .focusable(false)
                Text(look.style.label).font(.system(size: 13, weight: .semibold)).frame(minWidth: 60)
                Button { settings.prefs.lyrics.style = look.style.step(1) } label: { Image(systemName: "chevron.right").frame(width: 26, height: 30).contentShape(Rectangle()) }
                    .help("Next style")
                    .focusable(false)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
            .background(Capsule().fill(.ultraThinMaterial))
            .disabled(LyricStyle.allCases.count < 2)

            barButton("Lock Screen", icon: "lock") {}
                .disabled(true)
                .help("Lyrics on the lock screen come in a later step")
            barButton("Aesthetics", icon: "paintpalette") { toggle(.aesthetics) }
                .popover(isPresented: shown(.aesthetics), arrowEdge: .bottom) { aestheticsPanel }
        }
        .foregroundStyle(.white)
    }

    private func barButton(_ title: String, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .font(.system(size: 13, weight: .semibold))
                .padding(.horizontal, 12).frame(height: 30)
                .background(Capsule().fill(.ultraThinMaterial))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        // clicks only: the bar's buttons never take keyboard focus, so no focus ring and the arrow keys stay with the lyrics
        .focusable(false)
    }

    private func toggle(_ p: Panel) { popover = popover == p ? nil : p }
    private func shown(_ p: Panel) -> Binding<Bool> {
        Binding(get: { popover == p }, set: { if !$0, popover == p { popover = nil } })
    }

    private var sizePanel: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Size").font(.headline)
                Spacer()
                Text("\(Int((look.size * 100).rounded()))%").monospacedDigit().foregroundStyle(.secondary)
            }
            Slider(value: $settings.prefs.lyrics.size, in: LyricPrefs.sizeRange, step: 0.05)
            Button("Reset") { settings.prefs.lyrics.size = LyricPrefs().size }
                .disabled(look.size == LyricPrefs().size)
        }
        .padding(16).frame(width: 260)
    }

    private var fontPanel: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(LyricFont.allCases, id: \.self) { f in
                Button { settings.prefs.lyrics.font = f } label: {
                    HStack {
                        Text("Aa").font(LyricType.font(f, size: 20)).frame(width: 40, alignment: .leading)
                        Text(f.label)
                        Spacer()
                        if look.font == f { Image(systemName: "checkmark").foregroundStyle(.tint) }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8).frame(width: 240)
    }

    private var aestheticsPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle("Match the album cover", isOn: $settings.prefs.lyrics.matchAlbum).toggleStyle(.switch)
            Group {
                ColorPicker("Lyrics", selection: hsbColor(\.text), supportsOpacity: false)
                ColorPicker("Highlight", selection: hsbColor(\.highlight), supportsOpacity: false)
                ColorPicker("Secondary", selection: hsbColor(\.secondary), supportsOpacity: false)
            }
            .disabled(look.matchAlbum && player.artColors != nil)
            if look.matchAlbum && player.artColors != nil {
                Text("Turn off Match the album cover to pick your own colours.").font(.caption).foregroundStyle(.secondary)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Reactions", isOn: $settings.prefs.lyrics.reactions).toggleStyle(.switch)
                Text("In Thread, an emoji after words like heart, cry, fire, rain, stars or dance.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Hindi in Latin letters", isOn: $settings.prefs.lyrics.romanise).toggleStyle(.switch)
                Text("Picks romanised lyrics when there are some, and romanises Devanagari when there aren't.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            Toggle("Blur the cover", isOn: $settings.prefs.lyrics.blurCover).toggleStyle(.switch)
            VStack(alignment: .leading, spacing: 4) {
                Text("Darken the cover")
                Slider(value: $settings.prefs.lyrics.dim, in: 0...0.9)
                if look.matchAlbum, colors.dim > look.dim + 0.01 {
                    Text("This cover is light, so it's darkened a little more to keep the lyrics readable.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("Reset") {
                let d = LyricPrefs()
                settings.prefs.lyrics.matchAlbum = d.matchAlbum
                settings.prefs.lyrics.text = d.text
                settings.prefs.lyrics.highlight = d.highlight
                settings.prefs.lyrics.secondary = d.secondary
                settings.prefs.lyrics.blurCover = d.blurCover
                settings.prefs.lyrics.dim = d.dim
            }
        }
        .padding(16).frame(width: 280)
    }

    private func hsbColor(_ key: WritableKeyPath<LyricPrefs, HSB>) -> Binding<Color> {
        Binding(
            get: { Color(rgb: settings.prefs.lyrics[keyPath: key].rgb) },
            set: { new in
                guard let c = NSColor(new).usingColorSpace(.sRGB) else { return }
                settings.prefs.lyrics[keyPath: key] = HSB(h: c.hueComponent, s: c.saturationComponent, b: c.brightnessComponent)
            })
    }
}

/// The first style: the line being sung large in the middle, words lighting up as they're sung,
/// the line before and the next two small and dim around it.
struct FocusStyle: View {
    let lines: [LyricLine]
    let index: Int
    let sung: Int
    let base: CGFloat
    let font: LyricFont
    let colors: LyricColors
    /// A line was clicked as it was sung.
    var onPick: ((Int) -> Void)? = nil

    var body: some View {
        ZStack {
            VStack(spacing: base * 0.5) {
                ForEach(visible, id: \.self) { i in line(i).pickable(i, lines[i].text.isEmpty ? nil : onPick) }
            }
            .id(index)
            .transition(.asymmetric(
                insertion: .opacity.combined(with: .offset(y: base * 0.5)).animation(.smooth(duration: 0.4).delay(0.12)),
                removal: .opacity.combined(with: .offset(y: -base * 0.25)).animation(.easeIn(duration: 0.12))))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .animation(.default, value: index)
    }

    /// One line before the current one and two after.
    private var visible: [Int] {
        guard !lines.isEmpty else { return [] }
        let lo = max(0, index - 1), hi = min(lines.count - 1, max(index, 0) + 2)
        return lo <= hi ? Array(lo...hi) : []
    }

    @ViewBuilder
    private func line(_ i: Int) -> some View {
        let l = lines[i]
        if i == index {
            if l.text.isEmpty {
                BreathingDots(color: colors.secondary, size: base * 0.4)
                    .frame(height: base * 1.3)
            } else {
                WordWrap(spacing: base * 0.26, lineSpacing: base * 0.1) {
                    ForEach(Array(l.words.enumerated()), id: \.offset) { j, w in
                        Text(w.text.trimmingCharacters(in: .whitespaces))
                            .font(LyricType.font(font, size: base))
                            .foregroundStyle(Color(rgb: j < sung ? colors.highlight : colors.text).opacity(j < sung ? 1 : 0.45))
                            .animation(.easeOut(duration: 0.18), value: sung)
                    }
                }
            }
        } else if l.text.isEmpty {
            Color.clear.frame(height: 1)
        } else {
            Text(l.text)
                .font(LyricType.font(font, size: base * 0.55))
                .foregroundStyle(Color(rgb: colors.secondary))
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .opacity(i < index ? 0.4 : (i == index + 1 ? 0.6 : 0.4))
        }
    }
}

extension View {
    /// Clickable, with a pointing hand on hover, when there's something to do with the click.
    @ViewBuilder
    func pickable(_ i: Int, _ onPick: ((Int) -> Void)?) -> some View {
        if let onPick {
            self.contentShape(Rectangle())
                .onTapGesture { onPick(i) }
                .onHover { inside in if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() } }
                .help("Play from this line")
        } else {
            self
        }
    }
}

/// Three dots that breathe during an instrumental gap.
struct BreathingDots: View {
    let color: RGB
    let size: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            HStack(spacing: size * 0.6) {
                ForEach(0..<3) { k in
                    Circle()
                        .fill(Color(rgb: color))
                        .frame(width: size * 0.5, height: size * 0.5)
                        .opacity(0.35 + 0.65 * (0.5 + 0.5 * sin(t * 3 - Double(k) * 0.8)))
                }
            }
        }
    }
}

/// Lays words out like text: left to right, wrapping, each row centred.
struct WordWrap: Layout {
    var spacing: CGFloat
    var lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = rows(width: proposal.width ?? .infinity, subviews)
        let w = rows.map(\.width).max() ?? 0
        let h = rows.reduce(0) { $0 + $1.height } + lineSpacing * CGFloat(max(0, rows.count - 1))
        return CGSize(width: min(w, proposal.width ?? w), height: h)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews) {
            var x = bounds.midX - row.width / 2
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
            if !row.items.isEmpty && row.width + add > width {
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

enum LyricType {
    static func font(_ f: LyricFont, size: CGFloat) -> Font {
        switch f {
        case .system: .system(size: size, weight: .bold)
        case .rounded: .system(size: size, weight: .bold, design: .rounded)
        case .serif: .system(size: size, weight: .semibold, design: .serif)
        case .mono: .system(size: size * 0.9, weight: .semibold, design: .monospaced)
        case .avenir: .custom("Avenir Next", size: size).weight(.bold)
        case .futura: .custom("Futura", size: size).weight(.medium)
        case .georgia: .custom("Georgia", size: size).weight(.bold)
        }
    }
}

extension Color {
    init(rgb: RGB) { self.init(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b) }
}
