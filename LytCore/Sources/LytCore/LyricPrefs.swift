import Foundation

// How the lyrics look: size, font, style and colours. Saved inside Prefs as `lyrics`.

/// Seven typefaces that ship with macOS, so nothing needs licensing or downloading.
public enum LyricFont: String, CaseIterable, Codable, Sendable {
    case system, rounded, serif, mono, avenir, futura, georgia
    public var label: String {
        switch self {
        case .system: "Default"
        case .rounded: "Rounded"
        case .serif: "Serif"
        case .mono: "Mono"
        case .avenir: "Avenir Next"
        case .futura: "Futura"
        case .georgia: "Georgia"
        }
    }
}

/// The ways lyrics can be shown. Step 7 adds the rest; the switcher steps through these.
public enum LyricStyle: String, CaseIterable, Codable, Sendable {
    case focus, thread, wall, fisheye, trace, constellation, code, notifications, payments, map, autocomplete, departures, calendar, memo, subtitles, ink, rain
    public var label: String {
        switch self {
        case .focus: "Focus"
        case .thread: "Thread"
        case .wall: "Wall"
        case .fisheye: "Fisheye"
        case .trace: "Trace"
        case .constellation: "Stars"
        case .code: "Code"
        case .notifications: "Alerts"
        case .payments: "Payments"
        case .map: "Map"
        case .autocomplete: "Search"
        case .departures: "Departures"
        case .calendar: "Calendar"
        case .memo: "Memo"
        case .subtitles: "Film"
        case .ink: "Ink"
        case .rain: "Rain"
        }
    }
    public func step(_ by: Int) -> LyricStyle {
        let all = Self.allCases, i = all.firstIndex(of: self)!
        return all[((i + by) % all.count + all.count) % all.count]
    }
}

public struct LyricPrefs: Codable, Equatable, Sendable {
    public static let sizeRange = 0.5...2.0

    /// Text size as a share of the size that suits the window, 0.5...2 (shown as 50–200%).
    public var size: Double = 1
    public var font: LyricFont = .system
    public var style: LyricStyle = .focus
    /// Take the colours from the album cover; otherwise use the three below.
    public var matchAlbum: Bool = true
    public var text: HSB = HSB(h: 0, s: 0, b: 1)
    public var highlight: HSB = HSB(h: 0.58, s: 0.55, b: 1)
    public var secondary: HSB = HSB(h: 0, s: 0, b: 0.6)
    /// Blur the moving cover behind the lyrics.
    public var blurCover: Bool = true
    /// How much the cover is darkened behind the lyrics, 0...0.9.
    public var dim: Double = 0.45
    /// When a song only has plain lyrics, time them from what speech recognition hears (on this Mac).
    public var learnTiming: Bool = true
    /// The Thread style reacts to what's sung: an emoji after the word ("break my heart 💔", "cry 😢")…
    public var reactions: Bool = true
    /// Hindi lyrics in Latin letters: a romanised version when there is one, else the Devanagari romanised here.
    public var romanise: Bool = true
    /// When a song only has plain lyrics, time them from the line Spotify's own lyrics view highlights.
    public var learnFromSpotify: Bool = true

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LyricPrefs()
        size = ((try? c.decodeIfPresent(Double.self, forKey: .size)) ?? d.size).clamped(to: Self.sizeRange)
        font = (try? c.decodeIfPresent(LyricFont.self, forKey: .font)) ?? d.font
        style = (try? c.decodeIfPresent(LyricStyle.self, forKey: .style)) ?? d.style
        matchAlbum = (try? c.decodeIfPresent(Bool.self, forKey: .matchAlbum)) ?? d.matchAlbum
        text = (try? c.decodeIfPresent(HSB.self, forKey: .text)) ?? d.text
        highlight = (try? c.decodeIfPresent(HSB.self, forKey: .highlight)) ?? d.highlight
        secondary = (try? c.decodeIfPresent(HSB.self, forKey: .secondary)) ?? d.secondary
        blurCover = (try? c.decodeIfPresent(Bool.self, forKey: .blurCover)) ?? d.blurCover
        dim = ((try? c.decodeIfPresent(Double.self, forKey: .dim)) ?? d.dim).clamped(to: 0...0.9)
        learnTiming = (try? c.decodeIfPresent(Bool.self, forKey: .learnTiming)) ?? d.learnTiming
        reactions = (try? c.decodeIfPresent(Bool.self, forKey: .reactions)) ?? d.reactions
        romanise = (try? c.decodeIfPresent(Bool.self, forKey: .romanise)) ?? d.romanise
        learnFromSpotify = (try? c.decodeIfPresent(Bool.self, forKey: .learnFromSpotify)) ?? d.learnFromSpotify
    }

    /// The colours to draw with: from the cover when asked (and there is one), else the chosen three.
    public func colors(album: (primary: RGB, secondary: RGB)?) -> LyricColors {
        if matchAlbum, let album { return LyricColors.fromCover(album.primary, album.secondary, dim: dim) }
        return LyricColors(text: text.rgb, highlight: highlight.rgb, secondary: secondary.rgb, dim: dim)
    }
}

public struct LyricColors: Equatable, Sendable {
    public var text: RGB, highlight: RGB, secondary: RGB
    /// How much to darken the cover behind the lyrics: the chosen amount, or more if a light cover needs it.
    public var dim: Double

    /// Colours taken from the cover that stay readable (at least 4.5:1, the WCAG level for body text):
    /// a light cover is darkened further until the text reads, then the highlight is lightened until it does too.
    public static func fromCover(_ primary: RGB, _ secondary: RGB, dim: Double) -> LyricColors {
        let white = RGB(1, 1, 1)
        let text = white.mix(primary, 0.1)
        var dim = dim
        while Contrast.ratio(text, Contrast.behind(primary, dim: dim)) < 4.5 && dim < 0.9 { dim += 0.05 }
        let behind = Contrast.behind(primary, dim: dim)
        // the more colourful of the two makes the better highlight
        let pick = Contrast.saturation(secondary) > Contrast.saturation(primary) + 0.15 ? secondary : primary
        var hi = pick
        var t = 0.0
        while Contrast.ratio(hi, behind) < 4.5 && t < 1 { t += 0.05; hi = pick.mix(white, t) }
        return LyricColors(text: text, highlight: hi, secondary: text.mix(behind, 0.45), dim: dim)
    }
}

public enum Contrast {
    /// WCAG relative luminance.
    public static func luminance(_ c: RGB) -> Double {
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// WCAG contrast ratio, 1...21.
    public static func ratio(_ a: RGB, _ b: RGB) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    public static func saturation(_ c: RGB) -> Double {
        let hi = max(c.r, c.g, c.b), lo = min(c.r, c.g, c.b)
        return hi == 0 ? 0 : (hi - lo) / hi
    }

    /// Roughly what the lyrics sit on: the cover's main colour, darkened. At least as bright as a light cover
    /// dimmed a little, so the check errs on the side of more contrast.
    public static func behind(_ primary: RGB, dim: Double) -> RGB {
        primary.mix(RGB(0, 0, 0), min(0.9, max(0.25, dim)))
    }
}
