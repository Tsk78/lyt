import Foundation

/// The desktop vinyl: a room we rendered, with the cover on the sleeve and the record spinning.
public struct VinylPrefs: Codable, Equatable, Sendable {
    public var on: Bool = false
    public var scene: VinylScene = .afternoon
    public var framing: VinylFraming = .mid
    /// Only the deck and sleeves, with their shadows, over your own wallpaper.
    public var transparent: Bool = false
    /// `Prefs.allDisplays`, or one display's CGDirectDisplayID as a string.
    public var display: String = Prefs.allDisplays
    /// The cover on the sleeve leaning on the wall.
    public var coverOnSleeve: Bool = true
    /// A blank sleeve and record label while nothing plays.
    public var hideArtworkOnPause: Bool = false
    public var speed: VinylSpeed = .rpm33
    /// Fewer frames for the record on battery.
    public var saveEnergyOnBattery: Bool = true
    /// Late Night: the last few covers you played, in a pile on the desk.
    public var sleeveStack: Bool = true
    public var recordColor: VinylColor = .black
    public var finish: VinylFinish = .solid
    /// The cover as the record's label (otherwise a plain cream one).
    public var labelFromCover: Bool = true
    /// Late Night's lamp: steady, or brightening with the beat; warm, or the cover's colour.
    public var lamp: VinylLamp = .steady
    public var lampFromCover: Bool = false
    /// The line being sung, painted on the wall or as subtitles.
    public var lyrics: VinylLyrics = .off

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = VinylPrefs()
        on = (try? c.decodeIfPresent(Bool.self, forKey: .on)) ?? d.on
        scene = (try? c.decodeIfPresent(VinylScene.self, forKey: .scene)) ?? d.scene
        framing = (try? c.decodeIfPresent(VinylFraming.self, forKey: .framing)) ?? d.framing
        transparent = (try? c.decodeIfPresent(Bool.self, forKey: .transparent)) ?? d.transparent
        display = (try? c.decodeIfPresent(String.self, forKey: .display)) ?? d.display
        coverOnSleeve = (try? c.decodeIfPresent(Bool.self, forKey: .coverOnSleeve)) ?? d.coverOnSleeve
        hideArtworkOnPause = (try? c.decodeIfPresent(Bool.self, forKey: .hideArtworkOnPause)) ?? d.hideArtworkOnPause
        speed = (try? c.decodeIfPresent(VinylSpeed.self, forKey: .speed)) ?? d.speed
        saveEnergyOnBattery = (try? c.decodeIfPresent(Bool.self, forKey: .saveEnergyOnBattery)) ?? d.saveEnergyOnBattery
        sleeveStack = (try? c.decodeIfPresent(Bool.self, forKey: .sleeveStack)) ?? d.sleeveStack
        recordColor = (try? c.decodeIfPresent(VinylColor.self, forKey: .recordColor)) ?? d.recordColor
        finish = (try? c.decodeIfPresent(VinylFinish.self, forKey: .finish)) ?? d.finish
        labelFromCover = (try? c.decodeIfPresent(Bool.self, forKey: .labelFromCover)) ?? d.labelFromCover
        lamp = (try? c.decodeIfPresent(VinylLamp.self, forKey: .lamp)) ?? d.lamp
        lampFromCover = (try? c.decodeIfPresent(Bool.self, forKey: .lampFromCover)) ?? d.lampFromCover
        lyrics = (try? c.decodeIfPresent(VinylLyrics.self, forKey: .lyrics)) ?? d.lyrics
    }
}

public enum VinylScene: String, Codable, CaseIterable, Sendable {
    case afternoon
    case lateNight = "late-night"
    /// A close-up of the deck itself.
    case deck

    public var label: String {
        switch self { case .afternoon: "Afternoon"; case .lateNight: "Late Night"; case .deck: "Deck" }
    }
    /// The framings rendered for this scene.
    public var framings: [VinylFraming] { self == .deck ? [.mid] : VinylFraming.allCases }
    /// Late Night has a stack of earlier sleeves on the desk.
    public var hasStack: Bool { self == .lateNight }
    /// The folder of rendered layers in the app, for a framing (one it has, else Mid).
    public func folder(_ f: VinylFraming) -> String { "\(rawValue)-\((framings.contains(f) ? f : .mid).rawValue)" }
}

public enum VinylFraming: String, Codable, CaseIterable, Sendable {
    case wide, mid, close
    public var label: String { switch self { case .wide: "Wide"; case .mid: "Mid"; case .close: "Close" } }
}

/// The record's colour: classic black, the cover's colours, or one of ours.
public enum VinylColor: String, Codable, CaseIterable, Sendable {
    case black, fromCover, bone, oxblood, cobalt, moss, amber, smoke

    public var label: String {
        switch self {
        case .black: "Black"; case .fromCover: "From the cover"; case .bone: "Bone"; case .oxblood: "Oxblood"
        case .cobalt: "Cobalt"; case .moss: "Moss"; case .amber: "Amber"; case .smoke: "Smoke"
        }
    }

    /// The vinyl's main colour and the one marbled or splattered through it.
    public func colors(cover: (primary: RGB, secondary: RGB)?) -> (base: RGB, second: RGB) {
        let white = RGB(0.95, 0.93, 0.9)
        switch self {
        case .black: return (RGB(0.035, 0.035, 0.04), RGB(0.5, 0.5, 0.52))
        case .fromCover:
            guard let cover else { return VinylColor.black.colors(cover: nil) }
            // a touch darker, so the grooves still read
            return (cover.primary.mix(RGB(0, 0, 0), 0.25), cover.secondary)
        case .bone: return (RGB(0.86, 0.82, 0.74), RGB(0.6, 0.55, 0.48))
        case .oxblood: return (RGB(0.36, 0.04, 0.06), white)
        case .cobalt: return (RGB(0.07, 0.2, 0.62), white)
        case .moss: return (RGB(0.2, 0.32, 0.14), RGB(0.85, 0.8, 0.5))
        case .amber: return (RGB(0.85, 0.5, 0.08), RGB(0.45, 0.16, 0.04))
        case .smoke: return (RGB(0.22, 0.22, 0.25), RGB(0.7, 0.7, 0.74))
        }
    }
}

public enum VinylLyrics: String, Codable, CaseIterable, Sendable {
    case off, wall, subtitles
    public var label: String { switch self { case .off: "Off"; case .wall: "On the wall"; case .subtitles: "Subtitles" } }
}

public enum VinylLamp: String, Codable, CaseIterable, Sendable {
    case steady, beat
    public var label: String { self == .steady ? "Steady" : "Follows the beat" }
}

public enum VinylFinish: String, Codable, CaseIterable, Sendable {
    case solid, marble, splatter
    public var label: String { switch self { case .solid: "Solid"; case .marble: "Marble"; case .splatter: "Splatter" } }
}

public enum VinylSpeed: String, Codable, CaseIterable, Sendable {
    case rpm33, rpm45, rpm78
    public var rpm: Double { switch self { case .rpm33: 100.0 / 3; case .rpm45: 45; case .rpm78: 78 } }
    public var label: String { switch self { case .rpm33: "33⅓"; case .rpm45: "45"; case .rpm78: "78" } }
    /// Seconds per turn.
    public var period: Double { 60 / rpm }
    /// Seconds per turn on screen. Real speeds (up to 1.3 turns a second) flicker and judder on a display, so the
    /// record turns far slower, the three speeds still in the same order.
    public var screenPeriod: Double { switch self { case .rpm33: 7; case .rpm45: 5.2; case .rpm78: 3.6 } }
}

/// Where the sleeve and the record land in a rendered scene (scene.json, written by mac/Scenes/build.py).
/// Points are 0…1 of the picture, from its top left; quads go top left, top right, bottom right, bottom left.
public struct VinylLayout: Codable, Equatable, Sendable {
    public var size: [Double]
    /// nil when the sleeve on the ledge is out of the picture.
    public var sleeve: [[Double]]?
    public var record: [[Double]]
    /// The pile of earlier sleeves (Late Night): each top face, bottom of the pile first.
    public var stack: [[[Double]]]?
    public var labelRatio: Double
    /// Where the lamp shade is, when it's in the picture: its centre (0…1 from the top left) and how far its
    /// glow reaches (a fraction of the picture's height).
    public var lamp: LampSpot?
    /// A patch of wall above the deck where lyrics can be painted, when it's in the picture.
    public var wall: [[Double]]?

    public struct LampSpot: Codable, Equatable, Sendable {
        public var center: [Double]
        public var radius: Double
    }

    public var aspect: Double { size[0] / size[1] }
}

public struct Point2: Equatable, Sendable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// A picture `aspect` wide per unit tall, filling a `width`×`height` area (cropped, centred), like a wallpaper.
public struct AspectFill: Sendable {
    public let scale: Double, offset: Point2
    public init(aspect: Double, width: Double, height: Double) {
        let s = max(width / aspect, height)   // the picture's height on screen
        scale = s
        offset = Point2((width - s * aspect) / 2, (height - s) / 2)
        self.aspect = aspect
    }
    private let aspect: Double
    /// A 0…1 point of the picture (from the top left) on screen.
    public func place(_ p: [Double]) -> Point2 { Point2(offset.x + p[0] * aspect * scale, offset.y + p[1] * scale) }
}

/// The perspective map taking the unit square (0,0) (1,0) (1,1) (0,1) to four corners, as a projective map.
public struct QuadMap: Equatable, Sendable {
    public let a, b, c, d, e, f, g, h: Double

    public init(_ q: [Point2]) {
        precondition(q.count == 4)
        let (x0, y0, x1, y1, x2, y2, x3, y3) = (q[0].x, q[0].y, q[1].x, q[1].y, q[2].x, q[2].y, q[3].x, q[3].y)
        let dx1 = x1 - x2, dx2 = x3 - x2, dx3 = x0 - x1 + x2 - x3
        let dy1 = y1 - y2, dy2 = y3 - y2, dy3 = y0 - y1 + y2 - y3
        var g = 0.0, h = 0.0
        if abs(dx3) > 1e-12 || abs(dy3) > 1e-12 {
            let den = dx1 * dy2 - dx2 * dy1
            g = (dx3 * dy2 - dx2 * dy3) / den
            h = (dx1 * dy3 - dx3 * dy1) / den
        }
        a = x1 - x0 + g * x1; b = x3 - x0 + h * x3; c = x0
        d = y1 - y0 + g * y1; e = y3 - y0 + h * y3; f = y0
        self.g = g; self.h = h
    }

    public func apply(_ u: Double, _ v: Double) -> Point2 {
        let w = g * u + h * v + 1
        return Point2((a * u + b * v + c) / w, (d * u + e * v + f) / w)
    }

    /// As a Core Animation transform (row-vector convention, m11…m44 in order) for a layer `width`×`height`
    /// whose anchor point and position are both (0, 0) in a top-left-origin parent.
    public func transform(width: Double, height: Double) -> [Double] {
        [a / width, d / width, 0, g / width,
         b / height, e / height, 0, h / height,
         0, 0, 1, 0,
         c, f, 0, 1]
    }
}
