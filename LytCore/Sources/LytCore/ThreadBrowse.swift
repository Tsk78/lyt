import Foundation

/// Live or browsing, for the Thread style. Live follows the song; browsing lets the whole song be scrolled, and a
/// click there plays from that line. Scrolling up leaves live; it comes back with "Back to live", after
/// `idleLimit` seconds with no scrolling, or when a scroll down runs into the end of the list.
/// Times are seconds on any steady clock (the app uses the system uptime).
public struct ThreadBrowse: Equatable, Sendable {
    public enum Scroll: Sendable { case up, down }

    /// What a click on a line does.
    public enum Click: Equatable, Sendable {
        /// Live: "this line is being sung now", the timing pin.
        case pin(Int)
        /// Browsing: play the song from here (player seconds).
        case seek(Double)
        case nothing
    }

    public static let idleLimit: Double = 10
    /// How far before a line a replay starts, so the line begins cleanly.
    public static let leadIn: Double = 0.4

    public private(set) var browsing = false
    public private(set) var lastScroll: Double = 0

    public init() {}

    /// A scroll over the thread. Returns true when it switched between live and browsing.
    @discardableResult
    public mutating func scrolled(_ way: Scroll, atEnd: Bool, at now: Double) -> Bool {
        if !browsing {
            guard way == .up else { return false }
            browsing = true
            lastScroll = now
            return true
        }
        lastScroll = now
        if way == .down, atEnd { browsing = false; return true }
        return false
    }

    /// Called now and then while browsing: back to live once it's been left alone long enough.
    @discardableResult
    public mutating func tick(at now: Double) -> Bool {
        guard browsing, now - lastScroll >= Self.idleLimit else { return false }
        browsing = false
        return true
    }

    /// Pointing at a line while browsing counts as still using it, so the thread doesn't jump back mid-aim.
    public mutating func touched(at now: Double) { if browsing { lastScroll = now } }

    public mutating func backToLive() { browsing = false }

    /// The two never mix: live clicks pin the timing, browsing clicks seek. Lines without words do nothing.
    public func click(line i: Int, lines: [LyricLine], nudge: Double, lead: Double) -> Click {
        guard lines.indices.contains(i), !lines[i].text.trimmingCharacters(in: .whitespaces).isEmpty else { return .nothing }
        return browsing ? .seek(Self.seekTarget(lineTime: lines[i].t, nudge: nudge, lead: lead)) : .pin(i)
    }

    /// Where the player should go so line `lineTime` starts cleanly: the inverse of how a player position becomes
    /// lyric time (`position − nudge + lead`), a little early, never before the start.
    public static func seekTarget(lineTime: Double, nudge: Double, lead: Double) -> Double {
        max(0, lineTime + nudge - lead - leadIn)
    }
}
