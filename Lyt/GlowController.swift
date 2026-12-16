import AppKit
import LytCore

/// One see-through, click-through window per lit display, above everything (menu bar and Dock included).
@MainActor
final class GlowController {
    private let settings: AppSettings
    private let player: PlayerBridge
    private let audio: AudioTap
    private let pulse: LyricPulse
    private var windows: [CGDirectDisplayID: GlowWindow] = [:]

    init(settings: AppSettings, player: PlayerBridge, audio: AudioTap, pulse: LyricPulse) {
        self.settings = settings
        self.player = player
        self.audio = audio
        self.pulse = pulse
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
        observe()
    }

    /// Re-run `update` whenever anything it reads from the settings changes.
    private func observe() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func update() {
        let prefs = settings.prefs
        let colors = settings.glowColors(album: player.artColors)
        // the light rests while nothing plays
        let moving = player.isPlaying
        // listen only while it's worth it: music playing and the light set to follow it
        let follows = prefs.motion == .musicSync || prefs.motion == .lyrics
        audio.want(.glow, prefs.lightOn && moving && follows)
        // the tap may also be running for lyrics; follow the beat only when asked to
        let beat = follows && audio.hearing == .listening
        let wanted = NSScreen.screens.filter { prefs.display == Prefs.allDisplays || String($0.displayID) == prefs.display }
        // a display that was chosen but is unplugged: light the main one rather than nothing
        let lit = wanted.isEmpty ? Array(NSScreen.screens.prefix(1)) : wanted
        let screens = prefs.lightOn ? lit : []
        let ids = Set(screens.map(\.displayID))

        for (id, window) in windows where !ids.contains(id) {
            window.orderOut(nil)
            windows[id] = nil
        }
        for screen in screens {
            let window = windows[screen.displayID] ?? GlowWindow(meter: audio.meter, pulse: pulse)
            windows[screen.displayID] = window
            window.show(on: screen, prefs: prefs, colors: colors, moving: moving, beat: beat)
        }
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }

    var isBuiltIn: Bool { CGDisplayIsBuiltin(displayID) != 0 }

    /// The camera housing, in this screen's own coordinates (origin bottom-left), or nil if there isn't one.
    var notchRect: CGRect? {
        guard safeAreaInsets.top > 0, let left = auxiliaryTopLeftArea, let right = auxiliaryTopRightArea else { return nil }
        // the side areas may come in global or local coordinates; bring them to local
        let shift = left.maxX > frame.width ? frame.minX : 0
        let minX = left.maxX - shift, maxX = right.minX - shift
        guard maxX > minX else { return nil }
        let h = safeAreaInsets.top
        return CGRect(x: minX, y: frame.height - h, width: maxX - minX, height: h)
    }
}

final class GlowWindow: NSWindow {
    private let glowView: GlowView

    init(meter: SharedMeter, pulse: LyricPulse) {
        glowView = GlowView(meter: meter, pulse: pulse)
        super.init(contentRect: .zero, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.screenSaverWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        contentView = glowView
    }

    func show(on screen: NSScreen, prefs: Prefs, colors: (primary: RGB, secondary: RGB), moving: Bool, beat: Bool) {
        if frame != screen.frame { setFrame(screen.frame, display: false) }
        glowView.configure(GlowView.Config(
            prefs: prefs, colors: colors, moving: moving, beat: beat,
            cornerRadius: screen.isBuiltIn ? 10 : 0,
            notch: prefs.notchCompatible ? screen.notchRect : nil))
        orderFrontRegardless()
    }
}
