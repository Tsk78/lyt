import Foundation

/// What Lyt hands the screen saver: the song, where it was and when, and its lyric lines already shifted to the
/// player's clock. The saver runs in Apple's sandboxed host, which can read files but can't ask Spotify or Music
/// anything, so it works the rest out itself. Written as `now.json` (with `cover.jpg`) in `SaverFeed.folder`.
public struct SaverFeed: Codable, Equatable, Sendable {
    public struct Line: Codable, Equatable, Sendable {
        public var t: Double
        public var text: String
        public init(t: Double, text: String) { self.t = t; self.text = text }
    }

    public var title: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var position: Double
    public var readAt: Date
    public var playing: Bool
    /// Changes whenever `cover.jpg` does, so the saver knows to load it again; nil without a cover.
    public var coverID: String?
    public var lines: [Line]

    public init(title: String, artist: String, album: String, duration: Double, position: Double, readAt: Date,
                playing: Bool, coverID: String?, lines: [Line]) {
        self.title = title; self.artist = artist; self.album = album; self.duration = duration; self.position = position
        self.readAt = readAt; self.playing = playing; self.coverID = coverID; self.lines = lines
    }

    /// `~/Library/Application Support/io.github.tsk78.lyt/screensaver`, for the real home folder (not a sandbox container's).
    public static func folder(home: String) -> URL {
        URL(fileURLWithPath: home).appendingPathComponent("Library/Application Support/io.github.tsk78.lyt/screensaver", isDirectory: true)
    }

    public func position(at date: Date) -> Double {
        playing ? min(duration, position + date.timeIntervalSince(readAt)) : position
    }

    /// The line being sung at `date`, or nil before the first line, in a gap, or past the end.
    public func line(at date: Date) -> Int? {
        let p = position(at: date)
        guard let i = lines.lastIndex(where: { $0.t <= p }), !lines[i].text.isEmpty else { return nil }
        return i
    }

    /// Lyt stopped updating (quit, or the song ran out long ago): show the clock alone.
    public func isStale(at date: Date) -> Bool {
        playing && position + date.timeIntervalSince(readAt) > duration + 30
    }

    /// Whether `other` says something new: a different song or state, or a position more than `slack` seconds
    /// away from where this one predicts (a seek). Plain playing along doesn't need rewriting.
    public func differs(from other: SaverFeed, slack: Double = 1.5) -> Bool {
        var a = self, b = other
        a.position = 0; b.position = 0; a.readAt = .distantPast; b.readAt = .distantPast
        return a != b || abs(position(at: other.readAt) - other.position) > slack
    }
}
