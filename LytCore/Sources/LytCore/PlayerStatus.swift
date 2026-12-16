/// "No lyrics? Here's why": everything that has to be true, in order, for one player.
public enum PlayerStatus {
    public enum Mark: Equatable, Sendable { case ok, no, waiting }

    public struct Item: Equatable, Sendable {
        public var mark: Mark
        public var title: String
        public var detail: String?
    }

    /// What Lyt knows about the lyrics for the song playing.
    public enum LyricsState: Equatable, Sendable {
        case idle, loading, found(LyricsTiming), none, failed(String)
    }

    public static func checklist(for player: Player, running: Bool, canRead: Bool?, now: NowPlaying?, lyrics: LyricsState) -> [Item] {
        var items = [Item(mark: running ? .ok : .no, title: "\(player.name) is open",
                          detail: running ? nil : "Open \(player.name) and play something.")]
        guard running else { return items }

        switch canRead {
        case true?: items.append(Item(mark: .ok, title: "Lyt can read what's playing"))
        case false?: items.append(Item(mark: .no, title: "Lyt can't read what's playing",
                                       detail: "Allow Lyt under \(player.name) in Privacy & Security › Automation, or ask again below."))
        case nil: items.append(Item(mark: .waiting, title: "Asking \(player.name) what's playing…"))
        }
        guard canRead == true else { return items }

        guard let now, now.player == player else {
            items.append(Item(mark: .no, title: "Nothing playing in \(player.name)"))
            return items
        }
        items.append(Item(mark: .ok, title: "Playing “\(now.title)”", detail: now.artist))

        switch lyrics {
        case .found(let timing): items.append(Item(mark: .ok, title: "Lyrics found, \(timing.label)"))
        case .loading: items.append(Item(mark: .waiting, title: "Looking for lyrics…"))
        case .none: items.append(Item(mark: .no, title: "No lyrics for this song", detail: "The free lyrics library (LRCLIB) doesn't have it yet."))
        case .failed(let why): items.append(Item(mark: .no, title: "Couldn't look up lyrics", detail: why))
        case .idle: break
        }
        return items
    }

    /// One dot per player in the top bar: green when it's the one being followed and its lyrics are found.
    public static func dot(for items: [Item]) -> Mark {
        if items.contains(where: { $0.mark == .no }) { return .no }
        if items.contains(where: { $0.mark == .waiting }) || items.count < 4 { return .waiting }
        return .ok
    }
}
