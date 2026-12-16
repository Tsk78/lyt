import Foundation

/// The now-playing card on the lock screen. Off unless asked for: it relies on a private macOS call that an update may break.
public struct LockScreenPrefs: Codable, Equatable, Sendable {
    public var on: Bool = false
    /// The line being sung, under the title.
    public var lyrics: Bool = true
    /// The player's body colour.
    public var finish: LockScreenFinish = .white

    public init() {}

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let d = LockScreenPrefs()
        on = (try? c.decodeIfPresent(Bool.self, forKey: .on)) ?? d.on
        lyrics = (try? c.decodeIfPresent(Bool.self, forKey: .lyrics)) ?? d.lyrics
        finish = (try? c.decodeIfPresent(LockScreenFinish.self, forKey: .finish)) ?? d.finish
    }
}

/// The lock-screen player's body.
public enum LockScreenFinish: String, Codable, CaseIterable, Sendable {
    case white, graphite
    public var label: String { self == .white ? "White" : "Graphite" }
}
