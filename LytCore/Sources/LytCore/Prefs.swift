import Foundation

// Everything the settings panel changes, saved as JSON in UserDefaults.
// Decoding fills any missing key with its default, so settings saved by an older version still load.

public enum AnimationMode: String, CaseIterable, Codable, Sendable {
    case musicSync, lyrics, flow, still
    public var label: String {
        switch self {
        case .musicSync: "Music Sync"
        case .lyrics: "Lyrics"
        case .flow: "Flow"
        case .still: "Still"
        }
    }
}

public struct Prefs: Codable, Equatable, Sendable {
    public static let allDisplays = "all"
    public static let thicknessRange = 2.0...40.0

    /// The light around the screen, on or off (the bulb in the now-playing window).
    public var lightOn: Bool = true
    public var gradient: GradientMode = .two
    public var motion: AnimationMode = .musicSync
    public var notchCompatible: Bool = false
    /// Visible width of the light at the screen's edge, in points.
    public var thickness: Double = 14
    /// How far the light spills inward, 0...1.
    public var glow: Double = 0.8
    public var overrideAlbumColor: Bool = false
    public var primary: HSB = HSB(h: 0.62, s: 0.85, b: 1)
    public var secondary: HSB = HSB(h: 0.83, s: 0.8, b: 1)
    /// `allDisplays`, or one display's CGDirectDisplayID as a string.
    public var display: String = Prefs.allDisplays
    public var showInDock: Bool = false
    /// Stop the display going to sleep while music plays.
    public var keepAwake: Bool = true
    public var lyrics: LyricPrefs = LyricPrefs()
    public var vinyl: VinylPrefs = VinylPrefs()
    public var turntable: TurntablePrefs = TurntablePrefs()
    public var lockScreen: LockScreenPrefs = LockScreenPrefs()

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = Prefs()
        lightOn = (try? c.decodeIfPresent(Bool.self, forKey: .lightOn)) ?? d.lightOn
        gradient = (try? c.decodeIfPresent(GradientMode.self, forKey: .gradient)) ?? d.gradient
        motion = (try? c.decodeIfPresent(AnimationMode.self, forKey: .motion)) ?? d.motion
        notchCompatible = (try? c.decodeIfPresent(Bool.self, forKey: .notchCompatible)) ?? d.notchCompatible
        thickness = ((try? c.decodeIfPresent(Double.self, forKey: .thickness)) ?? d.thickness)
            .clamped(to: Prefs.thicknessRange)
        glow = ((try? c.decodeIfPresent(Double.self, forKey: .glow)) ?? d.glow).clamped(to: 0...1)
        overrideAlbumColor = (try? c.decodeIfPresent(Bool.self, forKey: .overrideAlbumColor)) ?? d.overrideAlbumColor
        primary = (try? c.decodeIfPresent(HSB.self, forKey: .primary)) ?? d.primary
        secondary = (try? c.decodeIfPresent(HSB.self, forKey: .secondary)) ?? d.secondary
        display = (try? c.decodeIfPresent(String.self, forKey: .display)) ?? d.display
        showInDock = (try? c.decodeIfPresent(Bool.self, forKey: .showInDock)) ?? d.showInDock
        keepAwake = (try? c.decodeIfPresent(Bool.self, forKey: .keepAwake)) ?? d.keepAwake
        lyrics = (try? c.decodeIfPresent(LyricPrefs.self, forKey: .lyrics)) ?? d.lyrics
        vinyl = (try? c.decodeIfPresent(VinylPrefs.self, forKey: .vinyl)) ?? d.vinyl
        turntable = (try? c.decodeIfPresent(TurntablePrefs.self, forKey: .turntable)) ?? d.turntable
        lockScreen = (try? c.decodeIfPresent(LockScreenPrefs.self, forKey: .lockScreen)) ?? d.lockScreen
    }
}

extension Comparable {
    func clamped(to r: ClosedRange<Self>) -> Self { min(r.upperBound, max(r.lowerBound, self)) }
}
