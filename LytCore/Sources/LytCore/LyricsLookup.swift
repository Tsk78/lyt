import Foundation

/// Finds a song's lyrics on LRCLIB: two searches at once (by title and artist, and as free text), merged,
/// and the best entry picked. The search reply carries each entry's lyrics, which the picking compares. Only the title, artist and length are sent.
public enum LyricsLookup {
    public struct Found: Sendable {
        public var lines: [LyricLine]
        public var timing: LyricsTiming
        /// The record used, for the log.
        public var source: String
        /// Testing (`plainOnly`): the real timing, to measure learned timing against.
        public var truth: [LyricLine]? = nil

        public init(lines: [LyricLine], timing: LyricsTiming, source: String, truth: [LyricLine]? = nil) {
            self.lines = lines; self.timing = timing; self.source = source; self.truth = truth
        }
    }

    public enum Failure: Error, Equatable, Sendable {
        case offline, busy, server(Int), unreadable

        public var message: String {
            switch self {
            case .offline: "Couldn't reach the lyrics library. Check your internet connection."
            case .busy: "The lyrics library asked us to slow down. It'll try again with the next song."
            case .server(let code): "The lyrics library had a problem (error \(code)). It'll try again with the next song."
            case .unreadable: "The lyrics library sent a reply Lyt couldn't read."
            }
        }
    }

    public static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpAdditionalHeaders = ["User-Agent": "Lyt for Mac (open source; https://lrclib.net)", "Lrclib-Client": "Lyt for Mac"]
        c.timeoutIntervalForRequest = 15
        return URLSession(configuration: c)
    }()

    /// `romanised`: Hindi in Latin letters, picking a romanised entry when there is one and romanising Devanagari
    /// when there isn't.
    public static func find(title: String, artist: String, duration: Double, plainOnly: Bool = false, romanised: Bool = false,
                            session: URLSession = session) async -> Result<Found, Failure> {
        async let byFields = search(["track_name": title, "artist_name": artist], session)
        async let byText = search(["q": "\(title) \(artist)"], session)
        let results = await [byFields, byText]

        var hits: [LyricsHit] = [], seen = Set<Int>()
        for case .success(let list) in results {
            for h in list where seen.insert(h.id).inserted { hits.append(h) }
        }
        if hits.isEmpty, case .failure(let f) = results[0] { return .failure(f) }

        // best first; the search reply carries each entry's lyrics, so nothing more to fetch
        for best in LyricsLibrary.ranked(hits.filter { $0.instrumental != true }, title: title, artist: artist, duration: duration, romanised: romanised) {
            if plainOnly && best.syncedLyrics == nil { continue } // testing needs the real timing to compare with
            var (lines, timing) = LyricsLibrary.lines(from: best, duration: duration, plainOnly: plainOnly)
            if romanised { lines = lines.map(Romanise.line) }
            if timing == .none { continue }
            let length = best.duration > 0 ? "\(Int(best.duration)) s" : "length unknown"
            var found = Found(lines: lines, timing: timing, source: "\(best.trackName) · \(best.artistName) · \(best.albumName ?? "?") · \(length) · #\(best.id)")
            if plainOnly { found.truth = best.syncedLyrics.map { LyricsParse.lrc($0).filter { !$0.text.isEmpty } } }
            return .success(found)
        }
        return .success(Found(lines: [], timing: .none, source: "nothing found"))
    }

    static func search(_ query: [String: String], _ session: URLSession) async -> Result<[LyricsHit], Failure> {
        var c = URLComponents(url: LyricsLibrary.base.appending(path: "search"), resolvingAgainstBaseURL: false)!
        c.queryItems = query.filter { !$0.value.isEmpty }.map { URLQueryItem(name: $0.key, value: $0.value) }
        switch await fetch(c.url!, session) {
        case .success(let data):
            guard let hits = try? LyricsLibrary.decodeHits(data) else { return .failure(.unreadable) }
            return .success(hits)
        case .failure(let f): return .failure(f)
        }
    }

    static func fetch(_ url: URL, _ session: URLSession) async -> Result<Data, Failure> {
        do {
            let (data, response) = try await session.data(from: url)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 429 { return .failure(.busy) }
            guard (200..<300).contains(status) else { return .failure(.server(status)) }
            return .success(data)
        } catch {
            return .failure(.offline)
        }
    }
}
