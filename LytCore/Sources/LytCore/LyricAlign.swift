import Foundation

// Learning the timing of plain lyrics from what speech recognition hears in the song.
// Lines it recognizes become anchors (a known start time); the lines between anchors are spread out between them.
// Tested on real audio (2026-12-15): about half the lines are recognized, each within ~1 s.

/// A word speech recognition heard, at a song position in seconds.
public struct HeardWord: Equatable, Sendable {
    public var t: Double
    public var text: String
    public init(t: Double, text: String) { self.t = t; self.text = text }
}

public enum LyricAlign {
    /// Roughly how long a sung word takes: used to step back from the first word recognized to the line's start.
    static let perWord = 0.3

    /// A spelling-proof key for comparing a heard word with a lyric word, across scripts:
    /// Latin letters (any script is transliterated), no accents, doubled letters once, and vowels after the first
    /// letter dropped. "mainoo", "mainu" and "ਮੈਨੂੰ" all become "mn".
    public static func key(_ word: String) -> String {
        var t = word.applyingTransform(.toLatin, reverse: false) ?? word
        t = t.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
        t = String(t.unicodeScalars.filter { $0.value >= 97 && $0.value <= 122 }.map(Character.init))
        t = t.replacingOccurrences(of: "w", with: "v").replacingOccurrences(of: "z", with: "j").replacingOccurrences(of: "q", with: "k")
        var out = "", last: Character?
        for (i, c) in t.enumerated() {
            if c == last { continue }
            last = c
            if i > 0 && "aeiouyh".contains(c) { continue }
            out.append(c)
        }
        return out
    }

    static func keys(_ line: String) -> [String] {
        line.split { $0.isWhitespace || (($0.isPunctuation || $0.isSymbol) && $0 != "'") }
            .map { key(String($0)) }
            .filter { !$0.isEmpty }
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a == b || (a.count >= 3 && b.count >= 3 && a.prefix(3) == b.prefix(3))
    }

    /// Finds lyric lines in what was heard. `heard` must be sorted by time.
    /// Returns line index → the line's start, in song seconds.
    ///
    /// A line can match wherever at least half its words (and at least 2) are heard in order, close together.
    /// Of all those possible matches, it keeps the set that agrees with the lyrics' order and fits the most heard
    /// words. So when a repeated line (a chorus) was only heard once, it goes to whichever repeat lets the most
    /// other lines fit too, not just the first. Matches must also be plausibly spaced, going by the estimated times.
    public static func anchors(lines: [LyricLine], heard: [HeardWord]) -> [Int: Double] {
        struct Match { let line: Int; let first: Int; let last: Int; let t: Double; let hits: Int }
        let heardKeys = heard.map { key($0.text) }

        // every place each line could be
        var matches: [Match] = []
        for (i, line) in lines.enumerated() {
            let k = keys(line.text)
            guard k.count >= 2 else { continue }
            let need = max(2, (k.count + 1) / 2)
            var seenFirst = Set<Int>()
            for s in heard.indices {
                var j = s, hits = 0, first: (index: Int, word: Int)?, end = s
                for (w, want) in k.enumerated() {
                    var look = j
                    while look < min(heard.count, j + 3) {
                        if same(heardKeys[look], want) {
                            hits += 1
                            if first == nil { first = (look, w) }
                            j = look + 1; end = look
                            break
                        }
                        look += 1
                    }
                }
                guard hits >= need, let first, seenFirst.insert(first.index).inserted,
                      heard[end].t - heard[first.index].t < Double(k.count) * 1.2 + 2 else { continue }
                let t = max(0, heard[first.index].t - Double(first.word) * perWord)
                matches.append(Match(line: i, first: first.index, last: end, t: t, hits: hits))
            }
        }
        guard !matches.isEmpty else { return [:] }
        matches.sort { ($0.line, $0.first) < ($1.line, $1.first) }

        // the best chain: lines and heard words both in order, plausibly spaced, most heard words fitted
        func plausible(_ a: Match?, _ b: Match) -> Bool {
            guard let a else { return b.t <= lines[b.line].t * 2 + 20 }
            let estGap = max(0, lines[b.line].t - lines[a.line].t)
            return a.line < b.line && a.last < b.first && b.t >= a.t + Double(b.line - a.line - 1) * 0.5
                && b.t - a.t <= estGap * 2 + 20
        }
        var best = [Int](repeating: 0, count: matches.count), parent = [Int](repeating: -1, count: matches.count)
        for b in matches.indices {
            best[b] = plausible(nil, matches[b]) ? matches[b].hits : Int.min / 2
            for a in 0..<b where best[a] > 0 && plausible(matches[a], matches[b]) && best[a] + matches[b].hits > best[b] {
                best[b] = best[a] + matches[b].hits
                parent[b] = a
            }
        }
        var out: [Int: Double] = [:]
        var at = best.indices.max { best[$0] < best[$1] }!
        guard best[at] > 0 else { return [:] }
        while at >= 0 {
            out[matches[at].line] = matches[at].t
            at = parent[at]
        }
        return out
    }

    /// The lines re-timed around the anchors: anchored lines start at their anchor, lines between two anchors are
    /// spread between them by length, and lines before the first or after the last keep their spacing, moved along
    /// with the nearest anchor (squeezed in if they'd run off either end of the song). Word timing is re-estimated.
    public static func retime(_ lines: [LyricLine], anchors: [Int: Double], duration: Double) -> [LyricLine] {
        let fixed = anchors.filter { $0.key >= 0 && $0.key < lines.count }.sorted { $0.key < $1.key }
        guard !fixed.isEmpty else { return lines }
        let old = lines.map(\.t)
        var t = old
        func weight(_ l: LyricLine) -> Double { l.text.isEmpty ? 2 : 1.5 + Double(l.text.filter(\.isLetter).count) / 2.5 }

        for (i, at) in fixed { t[i] = at }
        // between anchors: by length
        for (a, b) in zip(fixed, fixed.dropFirst()) {
            let span = b.value - a.value
            let w = (a.key..<b.key).map { weight(lines[$0]) }
            let total = w.reduce(0, +)
            var acc = 0.0
            for (n, i) in (a.key..<b.key).enumerated() {
                if i > a.key { t[i] = a.value + span * acc / total }
                acc += w[n]
            }
        }
        // before the first: same spacing, moved; squeezed into [0, first] if needed
        if let first = fixed.first, first.key > 0 {
            let shift = first.value - old[first.key]
            let moved = (0..<first.key).map { old[$0] + shift }
            if let lo = moved.first, lo < 0 {
                let from = old[0], to = old[first.key]
                for i in 0..<first.key { t[i] = to > from ? first.value * (old[i] - from) / (to - from) : 0 }
            } else {
                for i in 0..<first.key { t[i] = moved[i] }
            }
        }
        // after the last: same spacing, moved; squeezed before the end of the song if needed
        if let last = fixed.last, last.key < lines.count - 1 {
            let shift = last.value - old[last.key]
            let end = duration > 0 ? duration - 2 : .infinity
            let moved = ((last.key + 1)..<lines.count).map { old[$0] + shift }
            if let hi = moved.last, hi > end, end > last.value {
                let from = old[last.key], to = old[lines.count - 1]
                for i in (last.key + 1)..<lines.count { t[i] = last.value + (end - last.value) * (old[i] - from) / max(0.001, to - from) }
            } else {
                for (n, i) in ((last.key + 1)..<lines.count).enumerated() { t[i] = moved[n] }
            }
        }
        // keep the order strict
        for i in 1..<t.count where t[i] <= t[i - 1] { t[i] = t[i - 1] + 0.05 }

        let retimed = lines.enumerated().map { i, l in LyricLine(t: t[i], text: l.text) }
        return LyricsTime.withWords(retimed)
    }
}

/// What was learned about one song, saved so the next play is timed from the start.
extension LyricAlign {
    /// Anchors put together, all in the lyrics' order (a later line never starts before an earlier one).
    /// Where they disagree, a line the listener marked (`pinned`) beats one just heard (`new`), which beats one
    /// learned earlier (`old`).
    public static func merge(old: [Int: Double], new: [Int: Double], pinned: [Int: Double]) -> [Int: Double] {
        var kept: [Int: Double] = [:]
        func fits(_ line: Int, _ t: Double) -> Bool {
            kept.allSatisfy { k, kt in k == line || (k < line ? kt < t : kt > t) }
        }
        for source in [pinned, new, old] {
            for (line, t) in source.sorted(by: { $0.key < $1.key }) where kept[line] == nil && fits(line, t) {
                kept[line] = t
            }
        }
        return kept
    }

    /// Pins after the listener marks `line` as starting at `t`: earlier pins that now contradict it go.
    public static func pin(_ line: Int, at t: Double, to pins: [Int: Double]) -> [Int: Double] {
        var out = pins.filter { k, kt in k != line && (k < line ? kt < t : kt > t) }
        out[line] = t
        return out
    }
}

public struct LearnedTiming: Codable, Equatable, Sendable {
    /// Which lyrics this applies to: if the lyrics change, the anchors no longer fit and are dropped.
    public var lyricsKey: String
    /// Line index → start in song seconds.
    public var anchors: [Int: Double]
    /// Of those, the lines the listener marked by clicking (they win over what speech recognition hears).
    public var pinned: [Int]?

    public init(lyricsKey: String, anchors: [Int: Double], pinned: [Int]? = nil) {
        self.lyricsKey = lyricsKey; self.anchors = anchors; self.pinned = pinned
    }

    /// A short fingerprint of the lines' text.
    public static func key(for lines: [LyricLine]) -> String {
        var hash: UInt64 = 1469598103934665603 // FNV-1a
        for byte in lines.map(\.text).joined(separator: "\n").utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
        return "\(lines.count)-\(String(hash, radix: 36))"
    }
}

/// How late someone clicks a line after it starts: they hear it, recognise it, then click.
/// Starts at a typical 0.5 s and learns from clicks on lyrics with real timing, where the true start is known.
public struct ClickLateness: Codable, Equatable, Sendable {
    public private(set) var sum: Double
    public private(set) var count: Int

    /// The typical lateness counts as this many clicks, so a few odd clicks don't swing it.
    static let prior = (seconds: 0.5, weight: 4)
    /// A click this far from the true start (seconds) is a click on lyrics that are off, not lateness.
    public static let plausible = -0.5...1.5

    public init() { sum = 0; count = 0 }

    /// Seconds to take off a click's time.
    public var seconds: Double {
        let w = Double(Self.prior.weight)
        return ((Self.prior.seconds * w + sum) / (w + Double(count))).clamped(to: 0.15...1.2)
    }

    /// One click, `late` seconds after the line's true start. False (and not counted) if it isn't plausible.
    @discardableResult
    public mutating func add(_ late: Double) -> Bool {
        guard Self.plausible.contains(late) else { return false }
        // the newest 40 clicks matter: older ones fade
        if count >= 40 { sum *= 39.0 / 40.0; count = 39 }
        sum += late
        count += 1
        return true
    }
}
