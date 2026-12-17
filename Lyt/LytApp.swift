import AppKit
import os
import SwiftUI

@main
struct LytApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            SettingsPanel(settings: delegate.settings, player: delegate.player, audio: delegate.audio, lyrics: delegate.lyrics, openPlayer: { delegate.openPlayer() }, openLyrics: { delegate.openLyrics() }, openTurntable: { delegate.openTurntable() })
        } label: {
            Image(nsImage: MenuBarIcon.image).accessibilityLabel("Lyt")
        }
        .menuBarExtraStyle(.window)
    }
}

/// The menu-bar mark: the lyric line being sung (bright) over the next one (dimmer), drawn as a template so macOS
/// colours it for light and dark menu bars. Proportions from the mark's artwork (bars 194 and 146 wide, 38 and 36 high, 26 apart).
enum MenuBarIcon {
    static let image: NSImage = {
        let unit: CGFloat = 19 / 194
        let size = NSSize(width: 19, height: 16)
        let img = NSImage(size: size, flipped: true) { _ in
            let top = (size.height - 100 * unit) / 2
            NSColor.black.setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: top, width: 194 * unit, height: 38 * unit), xRadius: 19 * unit, yRadius: 19 * unit).fill()
            NSColor.black.withAlphaComponent(0.66).setFill()
            NSBezierPath(roundedRect: NSRect(x: 0, y: top + 64 * unit, width: 146 * unit, height: 36 * unit), xRadius: 18 * unit, yRadius: 18 * unit).fill()
            return true
        }
        img.isTemplate = true
        return img
    }()
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    let settings = AppSettings()
    let player = PlayerBridge()
    let audio = AudioTap()
    let lyrics = LyricsService()
    private var learner: TimingLearner?
    private(set) var spotifyReader: SpotifyLyricsReader?
    private var glow: GlowController?
    private var keepAwake: KeepAwake?
    private var vinyl: VinylController?
    private var lockScreen: LockScreenController?
    private var saverExport: SaverExport?
    private var debugPanel: NSWindow?
    private lazy var playerWindow = BleedWindowController(autosaveName: "LytNowPlaying") { [unowned self] in
        AnyView(NowPlayingView(settings: settings, player: player, audio: audio, lyrics: lyrics, openLyrics: { [unowned self] in openLyrics() }))
    }
    private lazy var lyricsWindow = BleedWindowController(autosaveName: "LytLyrics") { [unowned self] in
        AnyView(LyricsView(settings: settings, player: player, lyrics: lyrics, audio: audio))
    }

    private lazy var crate = CrateStore(player: player)
    private lazy var upNext = UpNextStore(account: SpotifyAccount(), player: player)
    private let turntableSound = TurntableSound()
    private lazy var turntableWindow = BleedWindowController(autosaveName: "LytTurntable") { [unowned self] in
        AnyView(TurntableView(settings: settings, player: player, lyrics: lyrics, crate: crate, upNext: upNext, sound: turntableSound))
    }

    func openPlayer() { playerWindow.show() }
    func openTurntable() { turntableWindow.show() }
    func openLyrics() { lyricsWindow.show() }

    /// Look up lyrics whenever the song changes.
    private func followLyrics() {
        withObservationTracking {
            lyrics.follow(player.now, romanise: settings.prefs.lyrics.romanise)
        } onChange: { [weak self] in
            Task { @MainActor in self?.followLyrics() }
        }
    }

    /// A seek: clicks and taps made around it go, since they may have used the position from before it.
    private func followSeeks() {
        // watch only the seek: what `jumped` reads must not wake this again
        let seek = withObservationTracking { player.lastSeek } onChange: { [weak self] in
            Task { @MainActor in self?.followSeeks() }
        }
        guard let seek, seek != handledSeek else { return }
        handledSeek = seek
        lyrics.jumped(unsureSince: seek.unsureSince)
    }
    private var handledSeek: PlayerBridge.Seek?

    /// Something shows lyrics (or is learning their timing), so seeks should be noticed fast.
    private func lyricsShowing() -> Bool {
        guard case .found = lyrics.state else { return false }
        if learner?.isListening == true || lyricsWindow.isShowing { return true }
        let p = settings.prefs
        if p.turntable.side == .lyrics, turntableWindow.isShowing { return true }
        if p.vinyl.on, p.vinyl.lyrics != .off, player.isPlaying { return true }
        if p.lockScreen.on, p.lockScreen.lyrics, Self.screenLocked() { return true }
        return false
    }

    private static func screenLocked() -> Bool {
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        return session?["CGSSessionScreenIsLocked"] as? Bool ?? false
    }

    /// Testing only: writes the recording once it's complete, and logs which song and where in it it started.
    private func finishRecording(_ recorder: DebugRecorder) {
        let log = Logger(subsystem: "io.github.tsk78.lyt", category: "record")
        let playing = player.now
        Task { [weak self] in
            while recorder.finishedStart == nil { try? await Task.sleep(for: .seconds(1)) }
            guard let self, let start = recorder.finishedStart else { return }
            let now = self.player.now ?? playing
            do {
                try recorder.write()
                log.notice("recorded \(recorder.url.path, privacy: .public): \(now?.title ?? "?", privacy: .public) by \(now?.artist ?? "?", privacy: .public), from \(now?.position(at: start) ?? -1, format: .fixed(precision: 2), privacy: .public) s")
            } catch {
                log.error("recording failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }

    /// For checking timing by hand: logs each line as it's sung (LYT_DEBUG_LYRICS=1).
    private func logSungLines() {
        let log = Logger(subsystem: "io.github.tsk78.lyt", category: "sung")
        var last = (-2, -1)
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, let now = self.player.now else { return }
                let pos = now.position(at: Date())
                let (i, sung) = self.lyrics.current(at: pos)
                guard (i, sung) != last, i >= 0 else { return }
                last = (i, sung)
                let line = self.lyrics.lines[i]
                let words = line.words.isEmpty ? line.text : line.words.prefix(sung).map(\.text).joined()
                log.debug("\(pos, format: .fixed(precision: 2), privacy: .public)s line \(i, privacy: .public): \(words, privacy: .public)")
            }
        }
    }

    /// Clicking the Dock icon (when it's shown) opens the player.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { openPlayer() }
        return true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        settings.applyDockPolicy()
        glow = GlowController(settings: settings, player: player, audio: audio, pulse: LyricPulse(player: player, lyrics: lyrics))
        keepAwake = KeepAwake(settings: settings, player: player)
        vinyl = VinylController(settings: settings, player: player, audio: audio, lyrics: lyrics)
        followLyrics()
        followSeeks()
        lockScreen = LockScreenController(settings: settings, player: player, lyrics: lyrics)
        saverExport = SaverExport(player: player, lyrics: lyrics)
        _ = crate // start collecting records for the crate
        learner = TimingLearner(settings: settings, player: player, lyrics: lyrics, audio: audio)
        spotifyReader = SpotifyLyricsReader(settings: settings, player: player, lyrics: lyrics)
        player.wantsFastPolling = { [unowned self] in lyricsShowing() }
        if CommandLine.arguments.contains("--open-player") { openPlayer() }
        if CommandLine.arguments.contains("--open-lyrics") { openLyrics() }
        if CommandLine.arguments.contains("--open-turntable") { openTurntable() }
        // testing only: the menu-bar panel in a plain window, so it can be screenshotted
        if let tab = ProcessInfo.processInfo.environment["LYT_DEBUG_PANEL"] {
            let w = NSWindow(contentRect: .init(x: 200, y: 100, width: 320, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
            w.title = "LytPanelTest"
            w.contentView = NSHostingView(rootView: SettingsPanel(settings: settings, player: player, audio: audio, lyrics: lyrics,
                                                                  openPlayer: {}, openLyrics: {}, openTurntable: {}, startTab: tab))
            w.isReleasedWhenClosed = false
            w.orderFrontRegardless()
            debugPanel = w
        }
        if ProcessInfo.processInfo.environment["LYT_DEBUG_LYRICS"] != nil { logSungLines() }
        if let recorder = audio.recorder { finishRecording(recorder) }
    }
}
