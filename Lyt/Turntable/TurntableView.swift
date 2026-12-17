import AppKit
import os
import LytCore
import SwiftUI

/// The turntable window: a record player seen from above. Drag the tonearm onto the record to play (anywhere on it:
/// that's where in the song it starts), back to its rest to pause. Beside it the lyrics or a clock; below, a crate of
/// records played lately to flip through and pick from.
struct TurntableView: View {
    static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "turntable")
    @Bindable var settings: AppSettings
    let player: PlayerBridge
    let lyrics: LyricsService
    let crate: CrateStore
    let upNext: UpNextStore
    let sound: TurntableSound

    @State private var visible = true
    @State private var art: DeckArt?
    @State private var record: (key: String, image: CGImage)?
    /// While dragging: the arm's angle, and how far the grab point was from the arm's own angle.
    @State private var dragAngle: Double?
    @State private var grabOffset = 0.0
    @State private var dragIgnored = false
    /// After letting go on the record, hold the arm there until the player catches up.
    @State private var held: (angle: Double, until: Date)?
    @State private var tick = 0

    private var prefs: TurntablePrefs {
        var p = settings.prefs.turntable
        // testing only: LYT_DEBUG_TURNTABLE=nothing,quiet,nocrate
        if let d = ProcessInfo.processInfo.environment["LYT_DEBUG_TURNTABLE"] {
            if d.contains("nothing") { p.side = .nothing }
            if d.contains("clock") { p.side = .clock }
            if d.contains("quiet") { p.crackle = false }
        }
        return p
    }
    private var showCrate: Bool { !(ProcessInfo.processInfo.environment["LYT_DEBUG_TURNTABLE"] ?? "").contains("nocrate") }
    private var playing: Bool { player.isPlaying }

    var body: some View {
        GeometryReader { geo in
            let side = min(geo.size.height - 180, geo.size.width * (prefs.side == .nothing ? 0.9 : 0.58))
            VStack(spacing: 0) {
                HStack(spacing: 40) {
                    deck(side: max(240, side))
                    if prefs.side != .nothing {
                        SidePanel(side: prefs.side, player: player, lyrics: lyrics)
                            .frame(maxWidth: .infinity)
                    }
                }
                .padding(.horizontal, 44)
                .frame(maxHeight: .infinity)
                if showCrate {
                    CrateShelf(crate: crate, upNext: upNext, player: player, shows: $settings.prefs.turntable.shelf)
                        .frame(height: 150)
                }
            }
        }
        .background(room)
        .overlay(alignment: .topTrailing) { toolbar.padding(14) }
        .background(WindowVisibility(visible: $visible))
        .onAppear(perform: updateSound)
        .onChange(of: playing) { settle(); updateSound() }
        .onChange(of: visible) { updateSound() }
        .onChange(of: prefs) { updateSound() }
        .onChange(of: settings.prefs.vinyl) { record = nil }
        .onDisappear { sound.crackle(false, volume: 0) }
    }

    // MARK: - the deck

    private func deck(side: CGFloat) -> some View {
        let g = DeckGeometry(side: side)
        let arm = g.tonearm(labelRatio: 0.33)
        _ = tick
        // ticks once a second while playing, to move the arm along the song; everything else is Core Animation
        return TimelineView(.animation(minimumInterval: 1, paused: !visible || !playing)) { ctx in
            let target = armTarget(arm, at: ctx.date)
            let onRecord = { if case .record = arm.spot(angle: $0) { return true } else { return false } }(target)
            let holding = held.map { $0.until > ctx.date } ?? false
            DeckLayers(art: deckArt(g), record: recordImage(side: Int(g.recordR * 4)),
                       spinning: (playing || holding) && onRecord && dragAngle == nil,
                       period: prefs.speed.screenPeriod, arm: target, dragging: dragAngle != nil, visible: visible)
        }
        .frame(width: side, height: side)
        .contentShape(Rectangle())
        .gesture(armDrag(g: g, arm: arm))
        .onChange(of: player.art) { record = nil }
    }

    /// Where the arm should be: where it's dragged, held after a drop, along the song while playing, else at rest.
    private func armTarget(_ arm: Tonearm, at date: Date) -> Double {
        if let dragAngle { return dragAngle }
        if let held, held.until > date { return held.angle }
        guard playing, let n = player.now, n.duration > 0 else { return 0 }
        return arm.angle(progress: n.position(at: date) / n.duration)
    }

    /// The deck's still parts as pictures, drawn once per size.
    private func deckArt(_ g: DeckGeometry) -> DeckArt? {
        let key = Int(g.side)
        if let art, art.key == key { return art }
        guard let made = DeckArt(g: g) else { return nil }
        DispatchQueue.main.async { art = made }
        return made
    }

    /// The record itself: colours and finish from the desktop vinyl settings, the cover as its label.
    private func recordImage(side: Int) -> CGImage? {
        let v = settings.prefs.vinyl
        let key = "\(player.artKey ?? "-"):\(side)"
        if let record, record.key == key { return record.image }
        let label = v.labelFromCover ? player.art?.cgImage(forProposedRect: nil, context: nil, hints: nil) : nil
        let (base, second) = v.recordColor.colors(cover: player.artColors)
        guard let img = RecordArt.draw(label: label, base: base, second: second, finish: v.finish, side: side, labelRatio: 0.33)
        else { return nil }
        DispatchQueue.main.async { record = (key, img) }
        return img
    }

    // MARK: - dragging the arm

    private func armDrag(g: DeckGeometry, arm: Tonearm) -> some Gesture {
        DragGesture(minimumDistance: 2)
            .onChanged { v in
                if dragAngle == nil && !dragIgnored {
                    // only a grab on (or near) the arm moves it
                    let now = armTarget(arm, at: Date())
                    guard g.isOnArm(v.startLocation, angle: now) else { dragIgnored = true; return }
                    grabOffset = now - g.angle(at: v.startLocation)
                    held = nil
                }
                guard !dragIgnored else { return }
                let a = arm.limit(g.angle(at: v.location) + grabOffset)
                if let before = dragAngle, (arm.spot(angle: before) == .rest) != (arm.spot(angle: a) == .rest) { haptic() }
                dragAngle = a
            }
            .onEnded { _ in
                defer { dragIgnored = false; dragAngle = nil; settle() }
                guard let a = dragAngle else { return }
                switch arm.spot(angle: a) {
                case .rest:
                    if playing { player.send(.pause) }
                    if prefs.needleSound { sound.lift() }
                    haptic()
                case .record(let p):
                    held = (arm.angle(progress: p), Date().addingTimeInterval(2.5))
                    if let n = player.now, n.duration > 0, abs(n.position(at: Date()) - p * n.duration) > 2 {
                        player.send(.seek(p * n.duration))
                    }
                    if !playing { player.send(.play) }
                    if prefs.needleSound { sound.drop() }
                    haptic()
                }
            }
    }

    private func haptic() {
        guard prefs.haptics else { return }
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }

    /// Looks again once a held arm's hold runs out.
    private func settle() {
        Task { try? await Task.sleep(for: .seconds(2.6)); tick += 1 }
    }

    private func updateSound() {
        sound.crackle(prefs.crackle && playing && visible, volume: prefs.crackleVolume)
    }

    // MARK: - around it

    private var room: some View {
        ZStack {
            Color(red: 0.07, green: 0.06, blue: 0.055)
            RadialGradient(colors: [Color(red: 0.32, green: 0.22, blue: 0.14).opacity(0.55), .clear],
                           center: UnitPoint(x: 0.3, y: 0.35), startRadius: 10, endRadius: 700)
        }
        .ignoresSafeArea()
    }

    private var toolbar: some View {
        HStack(spacing: 6) {
            Menu {
                Picker("Speed", selection: $settings.prefs.turntable.speed) {
                    ForEach(VinylSpeed.allCases, id: \.self) { Text("\($0.label) rpm") }
                }
                Picker("Beside the record", selection: $settings.prefs.turntable.side) {
                    ForEach(TurntableSide.allCases, id: \.self) { Text($0.label) }
                }
                Divider()
                Toggle("Needle sound", isOn: $settings.prefs.turntable.needleSound)
                Toggle("Crackle", isOn: $settings.prefs.turntable.crackle)
                Toggle("Haptics", isOn: $settings.prefs.turntable.haptics)
            } label: {
                Label("\(prefs.speed.label)", systemImage: "dial.medium")
            }
            .menuStyle(.button).buttonStyle(.borderless).fixedSize()
            .help("Speed and turntable settings")
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.ultraThinMaterial, in: Capsule())
        .environment(\.colorScheme, .dark)
    }
}

/// Where everything sits on a deck `side` points square. The arm points straight down at rest (0°) and turns clockwise.
struct DeckGeometry {
    let side: CGFloat
    var center: CGPoint { CGPoint(x: side * 0.41, y: side * 0.53) }
    var platterR: CGFloat { side * 0.37 }
    var recordR: CGFloat { side * 0.35 }
    var pivot: CGPoint { CGPoint(x: side * 0.86, y: side * 0.15) }
    var armLength: CGFloat { side * 0.66 }

    func needle(_ deg: Double) -> CGPoint {
        let t = deg * .pi / 180
        return CGPoint(x: pivot.x - armLength * sin(t), y: pivot.y + armLength * cos(t))
    }

    func angle(at p: CGPoint) -> Double { atan2(-(p.x - pivot.x), p.y - pivot.y) * 180 / .pi }

    func isOnArm(_ p: CGPoint, angle: Double) -> Bool {
        let a = pivot, b = needle(angle)
        let ab = CGPoint(x: b.x - a.x, y: b.y - a.y), ap = CGPoint(x: p.x - a.x, y: p.y - a.y)
        let t = max(0, min(1, (ap.x * ab.x + ap.y * ab.y) / (ab.x * ab.x + ab.y * ab.y)))
        return hypot(p.x - (a.x + ab.x * t), p.y - (a.y + ab.y * t)) < side * 0.045
    }

    /// The swing worked out from this deck's shape: where the needle meets the edge, and the last groove near the label.
    func tonearm(labelRatio: Double) -> Tonearm {
        func reach(_ deg: Double) -> Double { Double(hypot(needle(deg).x - center.x, needle(deg).y - center.y) / recordR) }
        var lead = 18.0, inner = 38.0, found = false
        for d in stride(from: 0.0, through: 80, by: 0.1) {
            if !found, reach(d) <= 0.97 { lead = d; found = true }
            if found, reach(d) <= labelRatio * 1.15 { inner = d; break }
        }
        return Tonearm(lead: lead, inner: inner, grace: 3)
    }
}

/// The plinth and platter: drawn once, they don't move.
struct DeckBase: View {
    let g: DeckGeometry
    var body: some View {
        Canvas { ctx, size in
            let s = g.side
            let plinth = Path(roundedRect: CGRect(x: s * 0.02, y: s * 0.02, width: s * 0.96, height: s * 0.96), cornerRadius: s * 0.035)
            var shadowed = ctx
            shadowed.addFilter(.shadow(color: .black.opacity(0.6), radius: s * 0.03, x: 0, y: s * 0.02))
            shadowed.fill(plinth, with: .linearGradient(Gradient(colors: [Color(red: 0.40, green: 0.25, blue: 0.14), Color(red: 0.25, green: 0.15, blue: 0.08)]),
                                                         startPoint: .zero, endPoint: CGPoint(x: s, y: s)))
            // wood grain: long faint wavy lines, the same every time
            var seed: UInt64 = 7
            func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
            ctx.clip(to: plinth)
            for _ in 0..<70 {
                let y = rnd() * s, amp = rnd() * s * 0.012, phase = rnd() * 6
                var p = Path(); p.move(to: CGPoint(x: 0, y: y))
                for x in stride(from: 0, through: s, by: s / 40) { p.addLine(to: CGPoint(x: x, y: y + sin(x / s * 5 + phase) * amp)) }
                ctx.stroke(p, with: .color(.black.opacity(0.05 + rnd() * 0.08)), lineWidth: 0.6 + rnd() * 1.4)
            }
            // a thin bevel of light on the top edge
            ctx.stroke(plinth, with: .linearGradient(Gradient(colors: [.white.opacity(0.18), .clear]), startPoint: .zero, endPoint: CGPoint(x: 0, y: s * 0.3)), lineWidth: 1.5)
            // platter: a brushed metal ring under the record
            let c = g.center, pr = g.platterR
            let platter = Path(ellipseIn: CGRect(x: c.x - pr, y: c.y - pr, width: pr * 2, height: pr * 2))
            var lifted = ctx
            lifted.addFilter(.shadow(color: .black.opacity(0.5), radius: s * 0.012, y: s * 0.006))
            lifted.fill(platter, with: .conicGradient(Gradient(colors: [Color(white: 0.55), Color(white: 0.8), Color(white: 0.5), Color(white: 0.75), Color(white: 0.55)]), center: c))
            // speed buttons and a start light, bottom left
            for (i, on) in [true, false].enumerated() {
                let r = CGRect(x: s * (0.07 + Double(i) * 0.075), y: s * 0.9, width: s * 0.055, height: s * 0.03)
                ctx.fill(Path(roundedRect: r, cornerRadius: s * 0.008), with: .color(Color(white: on ? 0.75 : 0.6)))
            }
            ctx.fill(Path(ellipseIn: CGRect(x: s * 0.235, y: s * 0.905, width: s * 0.018, height: s * 0.018)), with: .color(Color(red: 1, green: 0.55, blue: 0.2).opacity(0.85)))
        }
        .frame(width: g.side, height: g.side)
        .allowsHitTesting(false)
    }
}

/// The tonearm pointing straight down from its pivot; the caller turns it.
struct ArmView: View {
    let g: DeckGeometry
    var body: some View {
        Canvas { ctx, _ in
            let s = g.side, p = g.pivot
            let tip = CGPoint(x: p.x, y: p.y + g.armLength)
            var c = ctx
            c.addFilter(.shadow(color: .black.opacity(0.45), radius: s * 0.008, x: s * 0.01, y: s * 0.014))
            c.drawLayer { l in
                // counterweight behind the pivot
                l.fill(Path(roundedRect: CGRect(x: p.x - s * 0.028, y: p.y - s * 0.115, width: s * 0.056, height: s * 0.07), cornerRadius: s * 0.012),
                       with: .linearGradient(Gradient(colors: [Color(white: 0.35), Color(white: 0.7), Color(white: 0.3)]),
                                             startPoint: CGPoint(x: p.x - s * 0.028, y: 0), endPoint: CGPoint(x: p.x + s * 0.028, y: 0)))
                // the tube, with a slight kink toward the record near the end
                var tube = Path()
                tube.move(to: p)
                let bend = CGPoint(x: p.x, y: tip.y - s * 0.12)
                tube.addLine(to: bend)
                tube.addLine(to: CGPoint(x: tip.x - s * 0.02, y: tip.y - s * 0.035))
                l.stroke(tube, with: .linearGradient(Gradient(colors: [Color(white: 0.6), Color(white: 0.95), Color(white: 0.55)]),
                                                     startPoint: CGPoint(x: p.x - s * 0.01, y: 0), endPoint: CGPoint(x: p.x + s * 0.01, y: 0)),
                         style: StrokeStyle(lineWidth: s * 0.013, lineCap: .round, lineJoin: .round))
                // headshell with the cartridge
                var head = Path(roundedRect: CGRect(x: tip.x - s * 0.04, y: tip.y - s * 0.05, width: s * 0.045, height: s * 0.065), cornerRadius: s * 0.006)
                head = head.applying(CGAffineTransform(translationX: tip.x, y: tip.y).rotated(by: 0.35).translatedBy(x: -tip.x, y: -tip.y))
                l.fill(head, with: .color(Color(white: 0.12)))
                l.stroke(head, with: .color(.white.opacity(0.25)), lineWidth: 0.8)
                // finger lift
                l.fill(Path(roundedRect: CGRect(x: tip.x + s * 0.003, y: tip.y - s * 0.03, width: s * 0.03, height: s * 0.006), cornerRadius: s * 0.003),
                       with: .color(Color(white: 0.8)))
            }
        }
        .frame(width: g.side, height: g.side)
        .allowsHitTesting(false)
    }
}

/// The arm's base, on top of the arm.
struct PivotView: View {
    let g: DeckGeometry
    var body: some View {
        let s = g.side, r = s * 0.05
        ZStack {
            Circle().fill(Color(white: 0.18)).frame(width: r * 2.3, height: r * 2.3)
                .shadow(color: .black.opacity(0.5), radius: s * 0.006, y: s * 0.004)
            Circle().fill(RadialGradient(colors: [Color(white: 0.95), Color(white: 0.55)], center: UnitPoint(x: 0.35, y: 0.3), startRadius: 1, endRadius: r))
                .frame(width: r * 1.3, height: r * 1.3)
        }
        .position(g.pivot)
        .frame(width: s, height: s)
        .allowsHitTesting(false)
    }
}

/// Lyrics around the line being sung, or a clock.
private struct SidePanel: View {
    let side: TurntableSide
    let player: PlayerBridge
    let lyrics: LyricsService
    @State private var index = -1

    var body: some View {
        switch side {
        case .clock:
            TimelineView(.everyMinute) { ctx in
                VStack(alignment: .leading, spacing: 8) {
                    Text(ctx.date, format: .dateTime.hour().minute())
                        .font(.system(size: 96, weight: .thin, design: .rounded)).monospacedDigit()
                    Text(ctx.date, format: .dateTime.weekday(.wide).day().month(.wide))
                        .font(.title3).foregroundStyle(.secondary)
                    song.padding(.top, 24)
                }
            }
        case .lyrics:
            // the line may belong to the last song, which had more lines: keep it inside this one
            let i = min(index, lyrics.lines.count - 1)
            VStack(alignment: .leading, spacing: 18) {
                if lyrics.lines.isEmpty {
                    song
                } else {
                    ForEach(max(0, i - 1)...min(lyrics.lines.count - 1, max(0, i) + 2), id: \.self) { k in
                        let text = lyrics.lines.indices.contains(k) ? lyrics.lines[k].text : ""
                        Text(text.isEmpty ? "♪" : text)
                            .font(.system(size: k == i ? 30 : 22, weight: k == i ? .semibold : .regular, design: .serif))
                            .foregroundStyle(.white.opacity(k == i ? 0.95 : 0.35))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .animation(.easeInOut(duration: 0.35), value: i)
            // wake only when the line changes (and twice a second at most otherwise, to catch a seek)
            .task(id: "\(player.now?.trackID ?? "")\(lyrics.lines.count)") {
                while !Task.isCancelled {
                    let pos = player.now?.position(at: Date()) ?? 0
                    let now = lyrics.current(at: pos).index
                    if now != index { index = now }
                    let wait = lyrics.untilNextChange(at: pos) ?? 0.5
                    try? await Task.sleep(for: .seconds(min(0.5, max(0.03, wait + 0.01))))
                }
            }
        case .nothing:
            EmptyView()
        }
    }

    @ViewBuilder private var song: some View {
        if let n = player.now {
            VStack(alignment: .leading, spacing: 4) {
                Text(n.title).font(.title2.weight(.semibold))
                Text(n.artist).foregroundStyle(.secondary)
            }
        } else {
            Text("Nothing playing").foregroundStyle(.secondary)
        }
    }
}

/// Records on a wooden shelf: each sleeve stands on the plank with its record peeking out to the right.
/// The shelf holds either what you played lately or Spotify's queue (the two labels at its front switch).
/// Pointing at one lifts it and slides the record out a little; clicking plays it. ‹ › page along the shelf.
private struct CrateShelf: View {
    let crate: CrateStore
    let upNext: UpNextStore
    let player: PlayerBridge
    @Binding var shows: TurntableShelf
    @State private var hovered: String?
    @State private var first: String?
    /// The name written on the plank's front: the record pointed at, kept a moment after the pointer leaves so it
    /// doesn't flicker while moving from one sleeve to the next.
    @State private var named: String?

    private struct Item: Identifiable {
        let id: String
        let cover: NSImage?
        /// What the plank's front says while it's pointed at.
        let name: String
        /// Its place in the queue, from 1 (Up next only).
        var order: Int? = nil
        /// Its record is the one on the deck, so the sleeve stands empty.
        var onDeck = false
        let play: () -> Void
    }

    private static let wood = Color(red: 0.93, green: 0.82, blue: 0.68)

    private var items: [Item] {
        switch shows {
        case .recent:
            return crate.crate.records.map { r in
                Item(id: r.id, cover: crate.thumb(r), name: Self.join(r.title, r.artist), onDeck: r.id == player.artKey) { [player] in
                    if let p = Player(rawValue: r.player) { player.send(.playTrack(r.trackID), to: p) }
                }
            }
        case .upNext:
            guard upNext.ready else { return [] }
            // when each one starts: what's left of this song, then the songs queued before it
            var wait = player.now.map { max(0, $0.duration - $0.position(at: Date())) }
            return upNext.items.enumerated().map { k, u in
                let when = wait.map { "in " + Self.clock($0) }
                if let w = wait, let d = u.duration { wait = w + d } else { wait = nil }
                return Item(id: u.id, cover: upNext.cover(u), name: Self.join(u.title, u.artist, when), order: k + 1) { [upNext] in upNext.play(k) }
            }
        }
    }

    private static func join(_ parts: String?...) -> String {
        parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: "  ·  ")
    }

    private static func clock(_ s: Double) -> String {
        let t = Int(s.rounded())
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }

    private let sleeve: CGFloat = 82
    /// how far each record shows past its sleeve, which is also the gap to the next sleeve
    private var peek: CGFloat { sleeve * 0.42 }
    private let plank: CGFloat = 34

    var body: some View {
        let records = items
        ZStack(alignment: .bottom) {
            ShelfPlank(height: plank)
                .padding(.horizontal, 22)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(alignment: .bottom, spacing: peek - 2) {
                    ForEach(records) { r in
                        ShelfRecord(cover: r.cover, size: sleeve, lifted: hovered == r.id, order: r.order, onDeck: r.onDeck)
                            .onHover { hovered = $0 ? r.id : (hovered == r.id ? nil : hovered) }
                            .onTapGesture(perform: r.play)
                            .accessibilityLabel(r.name)
                            .id(r.id)
                    }
                }
                .scrollTargetLayout()
                .padding(.leading, 52).padding(.trailing, 52 + peek)
                .padding(.top, 18)
                // the sleeves stand on the plank's top face
                .padding(.bottom, plank - 8)
            }
            .scrollPosition(id: $first, anchor: .leading)
            .scrollTargetBehavior(.viewAligned)
            .mask(LinearGradient(stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.03),
                                         .init(color: .black, location: 0.97), .init(color: .clear, location: 1)],
                                 startPoint: .leading, endPoint: .trailing))
            HStack(spacing: 18) {
                ForEach([TurntableShelf.upNext, .recent], id: \.self) { tab($0) }
                Rectangle().fill(Self.wood.opacity(0.25)).frame(width: 1, height: 10)
                    .opacity(nameShown == nil ? 0 : 1)
                Text((nameShown ?? " ").uppercased())
                    .font(.system(size: 10, weight: .medium)).tracking(1.2)
                    .foregroundStyle(Self.wood.opacity(0.85))
                    .lineLimit(1).truncationMode(.tail)
                    .opacity(nameShown == nil ? 0 : 1)
                    .animation(.easeOut(duration: 0.15), value: nameShown == nil)
                Spacer(minLength: 12)
                if records.count > 1 {
                    HStack(spacing: 14) {
                        pageButton("chevron.left", by: -1, records: records)
                        pageButton("chevron.right", by: 1, records: records)
                    }
                }
            }
            .padding(.horizontal, 50)
            .frame(height: plank * 0.62)
            .padding(.bottom, 2)
            if records.isEmpty {
                empty
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 52).padding(.bottom, plank + 22)
            }
        }
        .padding(.bottom, 14)
        .animation(.easeInOut(duration: 0.25), value: shows)
        .onChange(of: shows) { first = nil; named = nil }
        // testing only: LYT_DEMO_HOVER=2 points at the third record
        .onAppear {
            if DemoSong.on, let k = ProcessInfo.processInfo.environment["LYT_DEMO_HOVER"].flatMap(Int.init), k < items.count {
                hovered = items[k].id
            }
        }
        .onChange(of: hovered) { _, now in
            if let now { named = now; return }
            let left = named
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                if hovered == nil, named == left { named = nil }
            }
        }
        // the queue changes with every song, and when you add to it in Spotify
        .task(id: "\(shows == .upNext)|\(upNext.ready)|\(player.artKey ?? "")") {
            guard shows == .upNext, upNext.ready else { return }
            while !Task.isCancelled {
                await upNext.refresh()
                try? await Task.sleep(for: .seconds(20))
            }
        }
    }

    private var nameShown: String? { named.flatMap { id in items.first { $0.id == id }?.name } }

    /// One of the two labels at the shelf's front; the one showing is bright and underlined.
    private func tab(_ t: TurntableShelf) -> some View {
        Button { shows = t } label: {
            Text(t.label.uppercased())
                .font(.system(size: 10, weight: .semibold)).tracking(1.6)
                .foregroundStyle(Self.wood.opacity(shows == t ? 0.9 : 0.4))
                .overlay(alignment: .bottom) {
                    Rectangle().fill(Self.wood.opacity(shows == t ? 0.7 : 0)).frame(height: 1).offset(y: 3)
                }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .contextMenu {
            if t == .upNext, upNext.account.state == .signedIn {
                Button("Sign out of Spotify") { upNext.account.signOut() }
            }
        }
    }

    @ViewBuilder private var empty: some View {
        switch shows {
        case .recent:
            Text("Records you play will stand here.").font(.callout).foregroundStyle(.secondary)
        case .upNext:
            if player.now?.player == .music {
                Text("Up next works with Spotify. Music doesn't share its queue.").font(.callout).foregroundStyle(.secondary)
            } else if upNext.ready {
                Text(upNext.loaded ? "Nothing queued in Spotify." : "Reading your queue…").font(.callout).foregroundStyle(.secondary)
            } else {
                SpotifyConnect(account: upNext.account)
            }
        }
    }

    private func pageButton(_ symbol: String, by step: Int, records: [Item]) -> some View {
        Button {
            let i = records.firstIndex { $0.id == first } ?? 0
            let perPage = 6
            let j = min(max(0, i + step * perPage), max(0, records.count - 1))
            withAnimation(.easeInOut(duration: 0.4)) { first = records[j].id }
        } label: {
            Image(systemName: symbol).font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color(red: 0.93, green: 0.82, blue: 0.68).opacity(0.8))
                .frame(width: 18, height: 18).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(step < 0 ? "Earlier records" : "Later records")
    }
}

/// A sleeve standing upright with its record half out to the right, or empty when its record is on the deck.
/// Queued records carry a small round sticker with their place in line.
private struct ShelfRecord: View {
    let cover: NSImage?
    let size: CGFloat
    let lifted: Bool
    var order: Int? = nil
    var onDeck = false

    var body: some View {
        ZStack(alignment: .leading) {
            VinylDisc(label: cover)
                .frame(width: size * 0.94, height: size * 0.94)
                .offset(x: size * (lifted ? 0.56 : 0.44))
                .opacity(onDeck ? 0 : 1)
                .animation(.easeInOut(duration: 0.4), value: onDeck)
            Group {
                if let cover { Image(nsImage: cover).resizable().interpolation(.high) } else { Color(white: 0.18) }
            }
            .frame(width: size, height: size)
            .overlay(LinearGradient(colors: [.white.opacity(0.10), .clear, .black.opacity(0.12)], startPoint: .topLeading, endPoint: .bottomTrailing))
            .clipShape(RoundedRectangle(cornerRadius: 1.5))
            .shadow(color: .black.opacity(0.55), radius: 5, x: 3, y: 2)
            .overlay(alignment: .topLeading) {
                if let order {
                    Text("\(order)")
                        .font(.system(size: 9, weight: .bold).monospacedDigit())
                        .foregroundStyle(Color(red: 0.27, green: 0.17, blue: 0.09))
                        .frame(width: 16, height: 16)
                        .background(Circle().fill(Color(red: 0.93, green: 0.85, blue: 0.72)))
                        .shadow(color: .black.opacity(0.35), radius: 1, y: 0.5)
                        .padding(5)
                }
            }
        }
        .frame(width: size, height: size, alignment: .leading)
        .offset(y: lifted ? -12 : 0)
        .animation(.spring(duration: 0.3, bounce: 0.25), value: lifted)
        .contentShape(Rectangle())
    }
}

/// A black record: a little sheen, fine grooves and the cover as its label.
private struct VinylDisc: View {
    let label: NSImage?

    var body: some View {
        GeometryReader { g in
            let d = min(g.size.width, g.size.height)
            ZStack {
                Circle().fill(RadialGradient(colors: [Color(white: 0.16), Color(white: 0.07)], center: .center, startRadius: 0, endRadius: d / 2))
                ForEach(0..<9) { k in
                    Circle().stroke(Color.white.opacity(k % 2 == 0 ? 0.14 : 0.07), lineWidth: 0.7)
                        .padding(d * (0.04 + CGFloat(k) * 0.034))
                }
                Circle().fill(AngularGradient(colors: [.clear, .white.opacity(0.22), .clear, .clear, .white.opacity(0.16), .clear],
                                              center: .center))
                Circle().stroke(Color.white.opacity(0.28), lineWidth: 1)
                Group {
                    if let label { Image(nsImage: label).resizable() } else { Color(white: 0.3) }
                }
                .frame(width: d * 0.36, height: d * 0.36)
                .clipShape(Circle())
                Circle().fill(Color.black).frame(width: d * 0.035, height: d * 0.035)
            }
            .frame(width: d, height: d)
        }
        .shadow(color: .black.opacity(0.5), radius: 3, x: 2, y: 1)
    }
}

/// The plank the records stand on: a lit top face and a darker front, in warm wood.
private struct ShelfPlank: View {
    let height: CGFloat

    var body: some View {
        VStack(spacing: 0) {
            // top face, seen from a little above
            LinearGradient(colors: [Color(red: 0.55, green: 0.36, blue: 0.21), Color(red: 0.42, green: 0.26, blue: 0.14)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: height * 0.3)
            // front edge
            LinearGradient(colors: [Color(red: 0.36, green: 0.22, blue: 0.12), Color(red: 0.24, green: 0.14, blue: 0.07)],
                           startPoint: .top, endPoint: .bottom)
                .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1) }
        }
        .frame(height: height)
        .overlay(WoodGrain().opacity(0.25))
        .clipShape(RoundedRectangle(cornerRadius: 3))
        .shadow(color: .black.opacity(0.6), radius: 10, y: 6)
    }
}

/// A few faint lengthwise streaks, the same every time.
private struct WoodGrain: View {
    var body: some View {
        Canvas { ctx, size in
            var seed: UInt64 = 0x5eed
            func rnd() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
            for _ in 0..<26 {
                let y = rnd() * size.height
                var path = Path()
                path.move(to: CGPoint(x: 0, y: y))
                path.addCurve(to: CGPoint(x: size.width, y: y + (rnd() - 0.5) * 4),
                              control1: CGPoint(x: size.width * 0.3, y: y + (rnd() - 0.5) * 5),
                              control2: CGPoint(x: size.width * 0.7, y: y + (rnd() - 0.5) * 5))
                ctx.stroke(path, with: .color(rnd() > 0.5 ? .black.opacity(0.5) : .white.opacity(0.25)), lineWidth: 0.5 + rnd())
            }
        }
    }
}

/// Tells the view whether its window can be seen, so nothing turns or crackles behind other windows.
struct WindowVisibility: NSViewRepresentable {
    @Binding var visible: Bool

    func makeNSView(context: Context) -> Probe {
        let p = Probe()
        p.onChange = { v in
            DispatchQueue.main.async { if visible != v { visible = v } }
        }
        return p
    }
    func updateNSView(_ nsView: Probe, context: Context) {}

    final class Probe: NSView {
        var onChange: ((Bool) -> Void)?
        private func report(_ v: Bool) { last = v; onChange?(v) }
        private var tokens: [NSObjectProtocol] = []

        override func viewDidMoveToWindow() {
            tokens.forEach(NotificationCenter.default.removeObserver)
            tokens = []
            guard let w = window else { report(false); return }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.willCloseNotification] {
                let closing = name == NSWindow.willCloseNotification
                tokens.append(NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.report(closing ? false : self.window?.occlusionState.contains(.visible) ?? false)
                    }
                })
            }
            report(w.occlusionState.contains(.visible))
            // the occlusion notice doesn't always come when the window is first shown; a slow check catches it
            timer?.invalidate()
            timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, let w = self.window else { return }
                    let v = w.isVisible && w.occlusionState.contains(.visible)
                    if v != self.last { self.report(v) }
                }
            }
        }
        private var timer: Timer?
        private var last: Bool?
    }
}

/// Signing in to Spotify from the shelf: paste a client ID from your own Spotify developer app, then sign in in the browser.
private struct SpotifyConnect: View {
    @Bindable var account: SpotifyAccount
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            switch account.state {
            case .waiting:
                HStack(spacing: 10) {
                    Text("Finish signing in to Spotify in your browser.").font(.callout)
                    Button("Cancel") { account.signOut() }.controlSize(.small)
                }
            default:
                Text("Spotify keeps its queue to itself. Sign in once and the shelf shows what's next.").font(.callout)
                HStack(spacing: 8) {
                    TextField("Client ID", text: $account.clientID)
                        .textFieldStyle(.roundedBorder).controlSize(.small).frame(width: 250)
                        .onSubmit(account.signIn)
                    Button("Sign in", action: account.signIn).controlSize(.small)
                        .disabled(account.clientID.trimmingCharacters(in: .whitespaces).isEmpty)
                    if case .failed(let why) = account.state {
                        Text(why).font(.caption).foregroundStyle(Color(red: 1, green: 0.6, blue: 0.5))
                    }
                }
                HStack(spacing: 4) {
                    Text("Get one by creating an app at")
                    Link("developer.spotify.com", destination: URL(string: "https://developer.spotify.com/dashboard")!)
                    Text("with Web API and the redirect URI")
                    Button(copied ? "copied" : SpotifyAccount.redirect) {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(SpotifyAccount.redirect, forType: .string)
                        copied = true
                    }
                    .buttonStyle(.plain).underline().help("Copy")
                }
                .font(.caption).foregroundStyle(.secondary)
            }
        }
        .foregroundStyle(.primary)
    }
}
