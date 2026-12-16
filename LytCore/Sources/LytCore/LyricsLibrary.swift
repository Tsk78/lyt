import Foundation

/// A record or search result from LRCLIB (lrclib.net). The v2 search returns has* flags; a record carries the lyrics.
public struct LyricsHit: Decodable, Equatable, Sendable {
    public var id: Int
    public var trackName: String
    public var artistName: String
    public var albumName: String?
    public var duration: Double
    public var instrumental: Bool?
    public var hasWordSync: Bool?
    public var hasSyncedLyrics: Bool?
    public var hasPlainLyrics: Bool?
    public var syncedLyrics: String?
    public var plainLyrics: String?
    public var lyricsfile: String?

    private enum CodingKeys: String, CodingKey {
        case id, trackName, artistName, albumName, duration, instrumental, hasWordSync, hasSyncedLyrics, hasPlainLyrics,
             syncedLyrics, plainLyrics, lyricsfile
    }

    /// Only the id is required. LRCLIB's community entries sometimes leave the length or names empty (null);
    /// a length of 0 means "unknown".
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        trackName = (try? c.decodeIfPresent(String.self, forKey: .trackName)) ?? ""
        artistName = (try? c.decodeIfPresent(String.self, forKey: .artistName)) ?? ""
        albumName = try? c.decodeIfPresent(String.self, forKey: .albumName)
        duration = (try? c.decodeIfPresent(Double.self, forKey: .duration)) ?? 0
        instrumental = try? c.decodeIfPresent(Bool.self, forKey: .instrumental)
        hasWordSync = try? c.decodeIfPresent(Bool.self, forKey: .hasWordSync)
        hasSyncedLyrics = try? c.decodeIfPresent(Bool.self, forKey: .hasSyncedLyrics)
        hasPlainLyrics = try? c.decodeIfPresent(Bool.self, forKey: .hasPlainLyrics)
        syncedLyrics = try? c.decodeIfPresent(String.self, forKey: .syncedLyrics)
        plainLyrics = try? c.decodeIfPresent(String.self, forKey: .plainLyrics)
        lyricsfile = try? c.decodeIfPresent(String.self, forKey: .lyricsfile)
    }

    public init(id: Int, trackName: String, artistName: String, duration: Double, hasWordSync: Bool? = nil, hasSyncedLyrics: Bool? = nil, hasPlainLyrics: Bool? = nil) {
        self.id = id; self.trackName = trackName; self.artistName = artistName; self.duration = duration
        self.hasWordSync = hasWordSync; self.hasSyncedLyrics = hasSyncedLyrics; self.hasPlainLyrics = hasPlainLyrics
    }

    public var timing: LyricsTiming {
        if hasWordSync == true { return .words }
        if hasSyncedLyrics == true || syncedLyrics != nil { return .lines }
        if hasPlainLyrics == true || plainLyrics != nil { return .estimated }
        return .none
    }
}

public enum LyricsLibrary {
    public static let base = URL(string: "https://lrclib.net/api")!

    /// "Night Drive (feat. Mira) [Remix]" → "night drive", "Safarnama - From \"Ek Shaam\"" → "safarnama":
    /// for comparing titles and artists. Letters in any script are kept (Devanagari titles still compare).
    public static func norm(_ s: String) -> String {
        var t = s.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        t = t.replacing(/\(.*?\)|\[.*?\]|\s(feat|ft)\..*$|\s[-–—]\s(from|feat|ft)\b.*$/, with: "")
        t = t.replacing(/[^\p{L}\p{M}\p{N}]+/, with: " ")
        return t.trimmingCharacters(in: .whitespaces)
    }

    /// The best record for a song we know: word timing first, then line timing, then the closest length and title.
    public static func pick(_ hits: [LyricsHit], title: String, artist: String, duration: Double, romanised: Bool = false) -> LyricsHit? {
        ranked(hits, title: title, artist: artist, duration: duration, romanised: romanised).first
    }

    /// All records, best first (same scoring as `pick`). `romanised`: when some entries are in Devanagari, one
    /// already written in Latin letters is preferred.
    public static func ranked(_ hits: [LyricsHit], title: String, artist: String, duration: Double, romanised: Bool = false) -> [LyricsHit] {
        let agree = agreement(hits)
        let text: (LyricsHit) -> String = { $0.syncedLyrics ?? $0.plainLyrics ?? "" }
        let anyDevanagari = romanised && hits.contains { Romanise.hasDevanagari(text($0)) }
        let wt = norm(title), wa = norm(artist).split(separator: " ").first.map(String.init) ?? ""
        func score(_ h: LyricsHit) -> Double {
            var s: Double = switch h.timing { case .words: 120; case .lines: 100; case .learned, .estimated: 30; case .none: 0 }
            if h.instrumental == true { s -= 50 }
            let ht = norm(h.trackName)
            if !wt.isEmpty && ht == wt { s += 40 } else if !wt.isEmpty && (ht.contains(wt) || wt.contains(ht)) { s += 20 }
            if !wa.isEmpty && norm(h.artistName).contains(wa) { s += 25 }
            if duration > 0 && h.duration > 0 {
                let d = abs(h.duration - duration)
                s -= d <= 2 ? d : min(90, d * 4)
            }
            // lyrics that other entries for the song share beat a lone entry (say, another language's version
            // uploaded under the same title), even one with better timing
            s += Double(min(4, agree[h.id] ?? 0)) * 15
            if anyDevanagari {
                let t = text(h)
                if !t.isEmpty && !Romanise.hasDevanagari(t) && t.contains(where: { $0.isASCII && $0.isLetter }) { s += 45 }
            }
            if duration > 0 && h.duration <= 0 {
                s -= 30 // length unknown: counts as about 7–8 s off, so a close known length wins
            }
            return s
        }
        return hits.map { ($0, score($0)) }.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// For each entry that carries lyrics, how many other entries have mostly the same words.
    static func agreement(_ hits: [LyricsHit]) -> [Int: Int] {
        let words: [(Int, Set<Substring>)] = hits.compactMap { h in
            // compared in Latin letters, so the Devanagari and romanised versions of a song agree
            let raw = h.syncedLyrics ?? h.plainLyrics ?? ""
            let text = (Romanise.hasDevanagari(raw) ? Romanise.hindi(raw) : raw).lowercased().replacing(/\[[^\]]*\]/, with: " ")
            let set = Set(text.split { !$0.isLetter && !$0.isNumber })
            return set.count >= 5 ? (h.id, set) : nil
        }
        var out: [Int: Int] = [:]
        for (i, a) in words.enumerated() {
            out[a.0] = words.enumerated().filter { j, b in
                j != i && Double(a.1.intersection(b.1).count) / Double(a.1.union(b.1).count) >= 0.3
            }.count
        }
        return out
    }

    /// A search reply: every entry that can be read. One broken entry doesn't sink the rest.
    public static func decodeHits(_ data: Data) throws -> [LyricsHit] {
        try JSONDecoder().decode([Lossy<LyricsHit>].self, from: data).compactMap(\.value)
    }

    /// A record's lines, with word timing when it has it (estimated from line timing when it doesn't).
    /// `plainOnly` (testing): ignore the timing and use the words, as for a song that only has plain lyrics.
    public static func lines(from r: LyricsHit, duration: Double, plainOnly: Bool = false) -> (lines: [LyricLine], timing: LyricsTiming) {
        if plainOnly {
            let text = r.plainLyrics ?? r.syncedLyrics.map { LyricsParse.lrc($0).map(\.text).filter { !$0.isEmpty }.joined(separator: "\n") }
            guard let text, !text.isEmpty else { return ([], .none) }
            let d = duration > 0 ? duration : (r.duration > 0 ? r.duration : 200)
            return (LyricsTime.withWords(LyricsParse.spreadPlain(text, duration: d)), .estimated)
        }
        if r.hasWordSync == true, let file = r.lyricsfile {
            let lines = LyricsParse.lyricsfile(file)
            if lines.contains(where: { !$0.words.isEmpty }) { return (LyricsTime.withWords(lines), .words) }
        }
        if let synced = r.syncedLyrics, !synced.isEmpty {
            return (LyricsTime.withWords(LyricsParse.lrc(synced)), .lines)
        }
        if let plain = r.plainLyrics, !plain.isEmpty {
            let d = duration > 0 ? duration : (r.duration > 0 ? r.duration : 200)
            return (LyricsTime.withWords(LyricsParse.spreadPlain(plain, duration: d)), .estimated)
        }
        return ([], .none)
    }
}

/// Decodes to nil instead of failing, so one bad entry in a list is skipped.
struct Lossy<T: Decodable>: Decodable {
    let value: T?
    init(from decoder: Decoder) throws { value = try? T(from: decoder) }
}
