import AppKit
import LytCore
import IOKit.ps
import Observation

/// Puts the desktop vinyl on the chosen displays and keeps it in step with what's playing.
@MainActor
final class VinylController {
    private let settings: AppSettings
    private let player: PlayerBridge
    private let audio: AudioTap
    private let lyrics: LyricsService
    /// While lyrics show in the scene: wakes when the next line is due.
    private var lyricTask: Task<Void, Never>?
    /// While the lamp follows the beat: reads the bass level 30 times a second.
    private var lampTimer: Timer?
    private var windows: [CGDirectDisplayID: VinylWindow] = [:]
    private var loadedScene: [CGDirectDisplayID: String] = [:]
    private var lastCover: CGImage?
    /// The look last drawn, to redraw when a setting changes.
    private var shown: [String] = []
    private var coverFor: ObjectIdentifier?
    private var coverHidden = false
    /// Covers played before this one, newest first (for Late Night's pile of sleeves).
    private var earlier: [(id: ObjectIdentifier, image: CGImage)] = []

    init(settings: AppSettings, player: PlayerBridge, audio: AudioTap, lyrics: LyricsService) {
        self.lyrics = lyrics
        self.settings = settings
        self.player = player
        self.audio = audio
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(force: true) }
        }
        NotificationCenter.default.addObserver(forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update(force: false) }
        }
        observe()
    }

    private func observe() {
        withObservationTracking {
            update(force: false)
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func update(force: Bool) {
        var prefs = settings.prefs.vinyl
        // testing, without touching saved settings: LYT_DEBUG_VINYL=1, or =<scene>/<framing>[/<colour>/<finish>] (late-night/close/cobalt/marble)
        if let forced = Self.forced {
            prefs.on = true
            let parts = forced.split(separator: "/").map(String.init)
            if let s = parts.first.flatMap(VinylScene.init(rawValue:)) { prefs.scene = s }
            if parts.count > 1, let f = VinylFraming(rawValue: parts[1]) { prefs.framing = f }
            if parts.count > 2, let c = VinylColor(rawValue: parts[2]) { prefs.recordColor = c }
            if parts.count > 3, let f = VinylFinish(rawValue: parts[3]) { prefs.finish = f }
            if parts.contains("clear") { prefs.transparent = true }
            if parts.contains("wall") { prefs.lyrics = .wall }
            if parts.contains("subtitles") { prefs.lyrics = .subtitles }
            if parts.contains("beat") { prefs.lamp = .beat }
        }
        let screens = prefs.on ? NSScreen.screens.filter { prefs.display == Prefs.allDisplays || String($0.displayID) == prefs.display } : []
        let ids = Set(screens.map(\.displayID))
        for (id, w) in windows where !ids.contains(id) { w.orderOut(nil); windows[id] = nil }
        guard !screens.isEmpty else { coverFor = nil; followBeat(false); followLyrics(nil); return }

        let playing = player.isPlaying
        let hide = prefs.hideArtworkOnPause && !playing
        let art = hide ? nil : player.art
        let look = ["\(prefs.coverOnSleeve)", "\(prefs.sleeveStack)", prefs.recordColor.rawValue, prefs.finish.rawValue, "\(prefs.labelFromCover)"]
        let coverChanged = force || shown != look || art.map(ObjectIdentifier.init) != coverFor || hide != coverHidden
        if let art, let previous = coverFor, previous != ObjectIdentifier(art), let last = lastCover {
            earlier.removeAll { $0.id == previous }
            earlier.insert((previous, last), at: 0)
            earlier = Array(earlier.prefix(3))
        }
        coverFor = art.map(ObjectIdentifier.init); coverHidden = hide
        let cover = art?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        if let cover { lastCover = cover }
        let pile = prefs.scene.hasStack && prefs.sleeveStack ? earlier.map(\.image) : []
        let onBattery = prefs.saveEnergyOnBattery && Self.onBattery()

        for screen in screens {
            let w = windows[screen.displayID] ?? VinylWindow(screen: screen)
            let isNew = windows[screen.displayID] == nil
            windows[screen.displayID] = w
            w.load(scene: prefs.scene.folder(prefs.framing), clear: prefs.transparent)
            if force || isNew { w.place(on: screen) }
            if coverChanged || isNew || loadedScene[screen.displayID] != prefs.scene.folder(prefs.framing) + "\(prefs.transparent)" {
                let colors = prefs.recordColor.colors(cover: player.artColors)
                w.show(cover: cover, onSleeve: prefs.coverOnSleeve, earlier: pile,
                       record: (colors.base, colors.second, prefs.finish, prefs.labelFromCover))
                loadedScene[screen.displayID] = prefs.scene.folder(prefs.framing) + "\(prefs.transparent)"
            }
            w.spin(playing, speed: prefs.speed, frameRate: onBattery ? 30 : 60)
            if isNew { w.orderBack(nil) }
        }
        shown = look
        // the lamp (Late Night): tinted with the cover or warm; brighter on the beat
        let lit = prefs.scene == .lateNight
        lampColor = lit ? (prefs.lampFromCover ? (player.artColors?.primary ?? Self.warm) : Self.warm) : nil
        followLyrics(prefs.lyrics == .off || !playing ? nil : prefs)
        let beat = lit && prefs.lamp == .beat && playing
        followBeat(beat)
        if !beat {
            // steady: a cover tint shows gently; a warm steady lamp is already in the picture
            for w in windows.values { w.lamp(prefs.lampFromCover ? 0.35 : 0, color: lampColor) }
        }
    }

    private static let forced = ProcessInfo.processInfo.environment["LYT_DEBUG_VINYL"]

    private static let warm = RGB(1.0, 0.72, 0.42)
    private var lyricMode: VinylLyrics = .off
    private var lyricNight = false

    /// Shows the line being sung in every window, changing as lines come; nil stops and clears it.
    private func followLyrics(_ prefs: VinylPrefs?) {
        guard let prefs else {
            if lyricTask != nil || lyricMode != .off {
                lyricTask?.cancel(); lyricTask = nil
                for w in windows.values { w.lyric(nil, mode: lyricMode, night: lyricNight) }
                lyricMode = .off
            }
            return
        }
        guard lyricTask == nil || prefs.lyrics != lyricMode || (prefs.scene == .lateNight) != lyricNight else { return }
        lyricTask?.cancel()
        lyricMode = prefs.lyrics; lyricNight = prefs.scene == .lateNight
        lyricTask = Task { [weak self] in
            var last: Int?? = .none
            while !Task.isCancelled, let self {
                let pos = self.player.now?.position(at: Date()) ?? 0
                let (i, _) = self.lyrics.current(at: pos)
                let line: Int? = i >= 0 ? i : nil
                if last != .some(line) {
                    last = .some(line)
                    let text = line.flatMap { $0 < self.lyrics.lines.count ? self.lyrics.lines[$0].text : nil }
                    for w in self.windows.values { w.lyric(text, mode: self.lyricMode, night: self.lyricNight) }
                }
                let wait = self.lyrics.untilNextChange(at: pos) ?? 0.5
                try? await Task.sleep(for: .seconds(min(0.5, max(0.03, wait + 0.01))))
            }
        }
    }
    private var lampColor: RGB?

    private func followBeat(_ on: Bool) {
        audio.want(.vinyl, on)
        if !on { lampTimer?.invalidate(); lampTimer = nil; return }
        guard lampTimer == nil else { return }
        lampTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let level = min(1, self.audio.meter.level) * 0.75
                for w in self.windows.values where w.isShowing { w.lamp(level, color: self.lampColor) }
            }
        }
    }

    private static func onBattery() -> Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPSBatteryPowerValue
    }
}
