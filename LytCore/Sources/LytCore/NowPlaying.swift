import Foundation

public enum Player: String, CaseIterable, Sendable {
    case spotify, music

    public var bundleID: String { self == .spotify ? "com.spotify.client" : "com.apple.Music" }
    public var name: String { self == .spotify ? "Spotify" : "Music" }

    /// One line, fields split by tabs: state, title, artist, album, duration (s), position (s), artwork URL, track id.
    /// Only ever sent to a player that's already running (the caller checks), so it never launches one.
    public var stateScript: String {
        switch self {
        case .spotify:
            """
            tell application id "com.spotify.client"
                if player state is stopped then return "stopped"
                set t to current track
                return (player state as text) & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & ((duration of t) / 1000) & tab & player position & tab & (artwork url of t) & tab & (id of t)
            end tell
            """
        case .music:
            """
            tell application id "com.apple.Music"
                if player state is stopped then return "stopped"
                set t to current track
                return (player state as text) & tab & (name of t) & tab & (artist of t) & tab & (album of t) & tab & (duration of t) & tab & player position & tab & "" & tab & (persistent ID of t)
            end tell
            """
        }
    }

    public func controlScript(_ c: Control) -> String {
        let body: String
        switch c {
        case .playPause: body = "playpause"
        case .next: body = "next track"
        case .previous: body = "previous track"
        case .skip(let s): body = "set player position to (player position + (\(s)))"
        case .seek(let s): body = "set player position to \(String(format: "%.2f", max(0, s)))"
        case .play: body = "play"
        case .pause: body = "pause"
        case .playTrack(let id):
            let safe = id.filter { $0.isLetter || $0.isNumber || $0 == ":" }
            body = self == .spotify
                ? "play track \"\(safe)\""
                : "play (some track of library playlist 1 whose persistent ID is \"\(safe)\")"
        }
        return "tell application id \"\(bundleID)\" to \(body)"
    }
}

public enum Control: Sendable, Equatable {
    case playPause, next, previous
    case skip(seconds: Int)
    /// To this many seconds into the song.
    case seek(Double)
    case play, pause
    /// A track by the id `stateScript` reports (Spotify's URI, Music's persistent ID).
    case playTrack(String)
}

public struct NowPlaying: Equatable, Sendable {
    public var player: Player
    public var title: String
    public var artist: String
    public var album: String
    public var duration: Double
    public var position: Double
    public var playing: Bool
    public var artworkURL: URL?
    public var trackID: String
    /// When `position` was read, so the position can be worked out between reads.
    public var readAt: Date

    public init(player: Player, title: String, artist: String, album: String, duration: Double, position: Double,
                playing: Bool, artworkURL: URL?, trackID: String, readAt: Date) {
        self.player = player; self.title = title; self.artist = artist; self.album = album; self.duration = duration
        self.position = position; self.playing = playing; self.artworkURL = artworkURL; self.trackID = trackID; self.readAt = readAt
    }

    public func position(at now: Date) -> Double {
        playing ? min(duration, position + now.timeIntervalSince(readAt)) : position
    }

    /// Reads `Player.stateScript`'s reply. nil when stopped or unreadable.
    public static func parse(_ reply: String, from player: Player, at: Date = Date()) -> NowPlaying? {
        let f = reply.components(separatedBy: "\t")
        guard f.count >= 8, f[0] == "playing" || f[0] == "paused" else { return nil }
        // AppleScript writes decimals with the system's separator
        func num(_ s: String) -> Double { Double(s.replacingOccurrences(of: ",", with: ".").trimmingCharacters(in: .whitespaces)) ?? 0 }
        let art = f[6].trimmingCharacters(in: .whitespaces)
        return NowPlaying(player: player, title: f[1], artist: f[2], album: f[3], duration: num(f[4]), position: num(f[5]),
                          playing: f[0] == "playing", artworkURL: art.hasPrefix("https://") ? URL(string: art) : nil,
                          trackID: f[7].isEmpty ? "\(f[2])|\(f[1])" : f[7], readAt: at)
    }

    /// Of several players, the one to follow: a playing one first, else the one that changed most recently.
    public static func pick(_ candidates: [NowPlaying], previous: Player?) -> NowPlaying? {
        if let p = candidates.first(where: \.playing) { return p }
        return candidates.first { $0.player == previous } ?? candidates.first
    }
}
