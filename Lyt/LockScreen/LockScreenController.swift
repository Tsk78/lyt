import AppKit
import LytCore
import Observation
import SwiftUI

/// Puts a now-playing card on the lock screen while it's locked: cover, title, the line being sung, progress.
/// Clicks reach it (checked on macOS 27), so it has previous, play/pause and next; it never takes keyboard focus, so typing
/// the password is unaffected. It stays clear of the clock and the password field.
/// Made when the screen locks and thrown away when it unlocks, so nothing runs for it the rest of the time.
@MainActor
final class LockScreenController {
    private let settings: AppSettings
    private let player: PlayerBridge
    private let lyrics: LyricsService
    private var window: NSWindow?
    private var volume: OutputVolume?
    /// The screen is locked (the card belongs on it), and whether a screen saver is covering it right now.
    private var isLocked = false
    private var saverRunning = false

    init(settings: AppSettings, player: PlayerBridge, lyrics: LyricsService) {
        self.settings = settings
        self.player = player
        self.lyrics = lyrics
        let dnc = DistributedNotificationCenter.default()
        // testing only: renders the card with sample data to PNGs, to check the layout without locking
        if let dir = ProcessInfo.processInfo.environment["LYT_DEBUG_CARD_RENDER"] {
            PlayerCard.renderSamples(to: URL(fileURLWithPath: dir))
        }
        // testing only: shows the card in an ordinary window on the desktop for 20 s, to check the blur without locking
        if ProcessInfo.processInfo.environment["LYT_DEBUG_CARD_WINDOW"] != nil {
            DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
                self?.show(onLockScreen: false)
                DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.unlocked() }
            }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.locked() }
        }
        dnc.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.unlocked() }
        }
        // a screen saver that asks for the password locks the screen too: the card would sit on top of the saver,
        // so it steps aside while the saver runs and comes back on the lock screen when it stops
        dnc.addObserver(forName: .init("com.apple.screensaver.didstart"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saverStarted() }
        }
        dnc.addObserver(forName: .init("com.apple.screensaver.didstop"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.saverStopped() }
        }
    }

    private func saverStarted() {
        saverRunning = true
        hide()
    }

    private func saverStopped() {
        saverRunning = false
        if isLocked { locked() }
    }

    private func locked() {
        isLocked = true
        guard !saverRunning else { return }
        // testing only: LYT_DEBUG_LOCK=1 shows the card whatever the setting, and captures the screen after 4 s
        let debug = ProcessInfo.processInfo.environment["LYT_DEBUG_LOCK"] != nil
        guard settings.prefs.lockScreen.on || debug, SkyLight.available else { return }
        show(onLockScreen: true)
    }

    private func show(onLockScreen: Bool) {
        let debug = ProcessInfo.processInfo.environment["LYT_DEBUG_LOCK"] != nil
        guard window == nil, let screen = NSScreen.screens.first else { return } // the lock screen's clock and password are on the first display
        let f = screen.frame
        // between the clock (top quarter) and the account picture and password field (bottom sixth), centred
        let height = f.height * 0.58
        let v = PlayerCard.visible
        let size = CGSize(width: min(f.width * 0.9, height * v.width / v.height), height: height)
        let origin = CGPoint(x: f.midX - size.width / 2, y: f.minY + f.height * 0.185)
        // a panel that never activates Lyt or becomes key: the password field keeps the keyboard
        let w = NSPanel(contentRect: CGRect(origin: origin, size: size), styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.becomesKeyOnlyIfNeeded = true
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.canJoinAllSpaces, .stationary]
        let volume = OutputVolume()
        volume.start()
        self.volume = volume
        // the earbuds and cords are a 3D render, made once at the size the card is shown
        let earphones = PlayerCard.renderEarphones(scale: size.height / v.height * screen.backingScaleFactor)
        let card = FirstClickHostingView(rootView: LockCard(player: player, lyrics: lyrics, volume: volume, earphones: earphones,
                                                                 showLyrics: settings.prefs.lockScreen.lyrics,
                                                                 finish: settings.prefs.lockScreen.finish))
        // a frosted blur of whatever is behind the card, fading out towards its edges
        let root = NSView(frame: CGRect(origin: .zero, size: size))
        let blur = NSVisualEffectView(frame: root.bounds)
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.appearance = NSAppearance(named: .darkAqua)
        blur.maskImage = Self.softMask(size, feather: 70, radius: 90)
        blur.autoresizingMask = [.width, .height]
        root.addSubview(blur)
        card.frame = root.bounds
        card.autoresizingMask = [.width, .height]
        root.addSubview(card)
        w.contentView = root
        if onLockScreen {
            w.orderFrontRegardless()
            SkyLight.raiseAboveLockScreen(w)
        } else {
            w.level = .floating
            w.orderFrontRegardless()
        }
        window = w
        if debug {
            DispatchQueue.main.asyncAfter(deadline: .now() + 4) {
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
                p.arguments = ["-x", NSTemporaryDirectory() + "lyt-locked.png"]
                try? p.run()
            }
        }
    }

    /// A rounded rectangle the size of the card whose edges fade out over `feather` points.
    private static func softMask(_ size: CGSize, feather: CGFloat, radius: CGFloat) -> NSImage {
        NSImage(size: size, flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let inner = rect.insetBy(dx: feather, dy: feather)
            let path = CGPath(roundedRect: inner, cornerWidth: max(0, radius - feather), cornerHeight: max(0, radius - feather), transform: nil)
            // draw the shape far off the image and only its blurred shadow on it: a soft-edged fill
            let far: CGFloat = 100_000
            ctx.setShadow(offset: CGSize(width: -far, height: 0), blur: feather, color: NSColor.black.cgColor)
            ctx.translateBy(x: far, y: 0)
            ctx.addPath(path)
            ctx.setFillColor(NSColor.black.cgColor)
            ctx.fillPath()
            return true
        }
    }

    private func unlocked() {
        isLocked = false
        hide()
    }

    private func hide() {
        window?.orderOut(nil)
        window = nil
        volume?.stop()
        volume = nil
    }
}

/// Takes the first click, rather than spending it on bringing the window forward.
private final class FirstClickHostingView<V: View>: NSHostingView<V> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// The card: a small music player (`PlayerCard`) fed from the player, the lyrics and the output's volume.
private struct LockCard: View {
    let player: PlayerBridge
    let lyrics: LyricsService
    let volume: OutputVolume
    let earphones: NSImage?
    let showLyrics: Bool
    let finish: LockScreenFinish
    @State private var line = -1

    var body: some View {
        if let n = player.now {
            let lines = showLyrics ? lyrics.lines : []
            let hasLyrics = lines.contains { !$0.text.isEmpty }
            let current = line >= 0 && line < lines.count ? lines[line].text : ""
            let following = lines.dropFirst(max(0, line + 1)).first { !$0.text.isEmpty }?.text
            PlayerCard(now: n, art: player.art, earphones: earphones,
                       lyric: hasLyrics ? (current.isEmpty ? "♪" : current) : nil,
                       nextLyric: hasLyrics ? following : nil, lineID: line, finish: finish,
                       level: volume.level, outputName: volume.name, settable: volume.settable,
                       setVolume: { volume.set($0) },
                       previous: { player.send(.previous) }, playPause: { player.send(.playPause) },
                       next: { player.send(.next) })
                .task(id: "\(n.trackID)\(lyrics.lines.count)") {
                    // wake only when the line changes
                    while !Task.isCancelled {
                        let pos = player.now?.position(at: Date()) ?? 0
                        let i = lyrics.current(at: pos).index
                        if i != line { line = i }
                        let wait = lyrics.untilNextChange(at: pos) ?? 1
                        try? await Task.sleep(for: .seconds(min(1, max(0.05, wait + 0.01))))
                    }
                }
        }
    }
}
