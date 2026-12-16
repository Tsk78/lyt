import Foundation
import IOKit.pwr_mgt

/// Keeps the display from sleeping while music plays, if the setting is on.
/// Holds at most one power assertion and lets it go the moment playback stops or the setting is turned off.
@MainActor
final class KeepAwake {
    private let settings: AppSettings
    private let player: PlayerBridge
    private var assertion: IOPMAssertionID?
    /// Testing only: LYT_DEBUG_AWAKE=off acts as if the setting were off, =on as if it were on.
    private let debugOverride: Bool? = switch ProcessInfo.processInfo.environment["LYT_DEBUG_AWAKE"] {
    case "off": false
    case "on": true
    default: nil
    }

    init(settings: AppSettings, player: PlayerBridge) {
        self.settings = settings
        self.player = player
        observe()
    }

    deinit {
        if let assertion { IOPMAssertionRelease(assertion) }
    }

    /// Re-run `update` whenever the setting or playback changes.
    private func observe() {
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            Task { @MainActor in self?.observe() }
        }
    }

    private func update() {
        let on = debugOverride ?? settings.prefs.keepAwake
        let playing = player.isPlaying
        if on && playing { hold() } else { release() }
    }

    private func hold() {
        guard assertion == nil else { return }
        var id = IOPMAssertionID(0)
        let result = IOPMAssertionCreateWithName(
            kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
            IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Lyt: music playing" as CFString,
            &id)
        if result == kIOReturnSuccess { assertion = id }
    }

    private func release() {
        guard let id = assertion else { return }
        IOPMAssertionRelease(id)
        assertion = nil
    }
}
