import Foundation

/// The turntable window's settings.
public struct TurntablePrefs: Codable, Equatable, Sendable {
    /// A soft thump and hiss when the needle lands.
    public var needleSound: Bool = true
    /// Surface noise while the record plays.
    public var crackle: Bool = true
    /// 0…1.
    public var crackleVolume: Double = 0.35
    /// A tap on the trackpad as the needle crosses onto the record and lands.
    public var haptics: Bool = true
    public var speed: VinylSpeed = .rpm33
    /// What sits beside the record.
    public var side: TurntableSide = .lyrics
    /// What stands on the shelf below the record.
    public var shelf: TurntableShelf = .recent

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = TurntablePrefs()
        needleSound = (try? c.decodeIfPresent(Bool.self, forKey: .needleSound)) ?? d.needleSound
        crackle = (try? c.decodeIfPresent(Bool.self, forKey: .crackle)) ?? d.crackle
        crackleVolume = ((try? c.decodeIfPresent(Double.self, forKey: .crackleVolume)) ?? d.crackleVolume).clamped(to: 0...1)
        haptics = (try? c.decodeIfPresent(Bool.self, forKey: .haptics)) ?? d.haptics
        speed = (try? c.decodeIfPresent(VinylSpeed.self, forKey: .speed)) ?? d.speed
        side = (try? c.decodeIfPresent(TurntableSide.self, forKey: .side)) ?? d.side
        shelf = (try? c.decodeIfPresent(TurntableShelf.self, forKey: .shelf)) ?? d.shelf
    }
}

public enum TurntableSide: String, Codable, CaseIterable, Sendable {
    case lyrics, clock, nothing
    public var label: String { switch self { case .lyrics: "Lyrics"; case .clock: "Clock"; case .nothing: "Nothing" } }
}

public enum TurntableShelf: String, Codable, CaseIterable, Sendable {
    case recent, upNext
    public var label: String { switch self { case .recent: "Recently played"; case .upNext: "Up next" } }
}

/// Where the tonearm points, in degrees turned clockwise from its rest (0, off the record).
/// The needle meets the outer edge at `lead` and the last groove at `inner`; in between, the song's progress.
public struct Tonearm: Equatable, Sendable {
    public var lead: Double
    public var inner: Double
    /// How far short of `lead` still counts as on the record when let go.
    public var grace: Double

    public init(lead: Double = 18, inner: Double = 38, grace: Double = 3) {
        self.lead = lead; self.inner = inner; self.grace = grace
    }

    public enum Spot: Equatable, Sendable {
        case rest
        /// On the record, at this fraction of the song (0…1).
        case record(Double)
    }

    public func angle(progress: Double) -> Double { lead + (inner - lead) * progress.clamped(to: 0...1) }

    public func spot(angle: Double) -> Spot {
        angle < lead - grace ? .rest : .record(((angle - lead) / (inner - lead)).clamped(to: 0...1))
    }

    /// Keeps a dragged arm in its swing: a little past rest, a little past the last groove.
    public func limit(_ angle: Double) -> Double { angle.clamped(to: -4...(inner + 4)) }
}

/// Records played lately, newest first, for the crate.
public struct Crate: Codable, Equatable, Sendable {
    public struct Record: Codable, Equatable, Sendable, Identifiable {
        public var player: String
        public var trackID: String
        public var title: String
        public var artist: String
        public var album: String
        public var id: String { "\(player):\(trackID)" }

        public init(player: String, trackID: String, title: String, artist: String, album: String) {
            self.player = player; self.trackID = trackID; self.title = title; self.artist = artist; self.album = album
        }
    }

    public static let limit = 30
    public private(set) var records: [Record] = []

    public init(records: [Record] = []) { self.records = Array(records.prefix(Self.limit)) }

    /// Puts `r` on top; an earlier copy of the same track moves up rather than doubling. Returns what fell off the end.
    @discardableResult
    public mutating func add(_ r: Record) -> [Record] {
        records.removeAll { $0.id == r.id }
        records.insert(r, at: 0)
        guard records.count > Self.limit else { return [] }
        let dropped = Array(records[Self.limit...])
        records.removeLast(records.count - Self.limit)
        return dropped
    }
}
