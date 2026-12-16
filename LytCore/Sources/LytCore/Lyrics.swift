import Foundation

// Synced lyrics: parse them, time every word, and find what's being sung at a moment.
// Ported from the original backlit web app's (MIT, see NOTICE.md) lib/lrc.ts, with the same tests (test/lrc.test.ts → LyricsTests.swift).

public struct LyricWord: Equatable, Sendable {
    public var t: Double
    public var text: String
    public init(t: Double, text: String) { self.t = t; self.text = text }
}

/// A lyric line. An empty `text` marks an instrumental gap: the stage clears there.
public struct LyricLine: Equatable, Sendable {
    public var t: Double
    public var text: String
    public var end: Double?
    public var words: [LyricWord]
    public init(t: Double, text: String, end: Double? = nil, words: [LyricWord] = []) {
        self.t = t; self.text = text; self.end = end; self.words = words
    }
}

/// How the lyrics are timed, best first.
public enum LyricsTiming: String, Sendable {
    case words, lines, learned, estimated, none
    public var label: String {
        switch self {
        case .words: "timed word by word"
        case .lines: "timed line by line"
        case .learned: "timing learned from the audio"
        case .estimated: "words only, timing estimated"
        case .none: "no lyrics"
        }
    }
}

public enum LyricsParse {
    /// "[01:02.50]words" → lines sorted by time. Lines with several stamps repeat; runs of empty lines become one gap.
    /// Honours an [offset:±ms] tag the way players do (positive = lyrics come earlier).
    public static func lrc(_ src: String) -> [LyricLine] {
        var out: [LyricLine] = []
        var offset = 0.0
        let stamp = /^\[(\d{1,3}):(\d{1,2}(?:[.:]\d{1,3})?)\]/
        let offsetTag = /^\s*\[offset:\s*([+-]?\d+)\s*\]/.ignoresCase()
        let wordTag = /<\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?>/
        for raw in src.replacingOccurrences(of: "\r", with: "").split(separator: "\n", omittingEmptySubsequences: false) {
            if let m = raw.firstMatch(of: offsetTag) { offset = (Double(m.1) ?? 0) / 1000; continue }
            var rest = Substring(raw)
            var stamps: [Double] = []
            // stamps only at the start (spaces between them are fine)
            while let m = rest.drop(while: \.isWhitespace).prefixMatch(of: stamp) {
                stamps.append((Double(m.1) ?? 0) * 60 + (Double(m.2.replacingOccurrences(of: ":", with: ".")) ?? 0))
                rest = rest[m.range.upperBound...]
            }
            guard !stamps.isEmpty else { continue }
            // word-level <00:01.23> tags (enhanced LRC) are dropped here; words are timed by `withWords`
            let text = collapse(String(rest).replacing(wordTag, with: ""))
            for t in stamps { out.append(LyricLine(t: max(0, t - offset), text: text)) }
        }
        out.sort { $0.t < $1.t }
        return out.enumerated().filter { i, l in !l.text.isEmpty || !(i > 0 && out[i - 1].text.isEmpty) }.map(\.1)
    }

    /// Plain (unsynced) lyrics → lines spread evenly over the song, so they still flow.
    public static func spreadPlain(_ src: String, duration: Double) -> [LyricLine] {
        let lines = src.replacingOccurrences(of: "\r", with: "").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        guard !lines.isEmpty else { return [] }
        let start = min(12, duration * 0.08), span = max(1, duration - start - min(10, duration * 0.06))
        return lines.enumerated().map { i, text in LyricLine(t: start + span * Double(i) / Double(lines.count), text: text) }
    }

    /// LRCLIB's `lyricsfile` (YAML) → lines with word timings. Returns [] when it has no usable lines.
    public static func lyricsfile(_ yaml: String) -> [LyricLine] {
        var out = LyricsfileReader.lines(yaml)
        out.sort { $0.t < $1.t }
        // a gap marker after a line that ends well before the next one, so the stage can breathe in instrumentals
        var withGaps: [LyricLine] = []
        for (i, l) in out.enumerated() {
            withGaps.append(l)
            if let end = l.end, i + 1 < out.count, out[i + 1].t - end > 6 { withGaps.append(LyricLine(t: end + 0.8, text: "")) }
        }
        return withGaps
    }

    static func collapse(_ s: String) -> String {
        s.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

public enum LyricsTime {
    /// Index of the line playing at `t` seconds, or -1 before the first line.
    public static func lineAt(_ lines: [LyricLine], _ t: Double) -> Int {
        var lo = 0, hi = lines.count - 1, ans = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if lines[mid].t <= t { ans = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return ans
    }

    /// Lines without word timing get it estimated: words spread over the line, longer words take longer,
    /// at a believable singing pace (never stretched across a long instrumental gap).
    public static func withWords(_ lines: [LyricLine]) -> [LyricLine] {
        lines.enumerated().map { i, l in
            guard l.words.isEmpty, !l.text.isEmpty else { return l }
            let parts = l.text.split(separator: " ").map(String.init)
            guard !parts.isEmpty else { return l }
            let next = i + 1 < lines.count ? lines[i + 1].t : l.t + 6
            let pace = max(1.1, Double(parts.count) * 0.38)
            let span = max(0.4, min((l.end ?? next) - l.t, pace) * 0.92)
            let weight = parts.map { 1 + Double($0.count) * 0.18 }
            let total = weight.reduce(0, +)
            var acc = 0.0, words: [LyricWord] = []
            for (j, p) in parts.enumerated() {
                words.append(LyricWord(t: l.t + span * acc / total, text: j == parts.count - 1 ? p : p + " "))
                acc += weight[j]
            }
            var copy = l
            copy.words = words
            return copy
        }
    }

    /// How many of a line's words have been sung by `t`.
    public static func wordsAt(_ line: LyricLine?, _ t: Double) -> Int {
        guard let line else { return 0 }
        guard !line.words.isEmpty else { return line.text.isEmpty ? 0 : Int.max }
        var n = 0
        for w in line.words { if w.t <= t { n += 1 } else { break } }
        return n
    }
}

/// Just enough YAML for LRCLIB's lyricsfile: a `lines:` list of maps with text/start_ms/end_ms and a nested
/// `words:` list of text/start_ms. Plain, 'single' and "double" quoted scalars. Anything else is skipped.
enum LyricsfileReader {
    static func lines(_ yaml: String) -> [LyricLine] {
        var out: [LyricLine] = []
        var inLines = false
        var lineDash: Int? // indent of a line item's "- "
        var line: (t: Double?, text: String, end: Double?, words: [LyricWord])?
        var word: (t: Double?, text: String)?

        func flushWord() {
            if let w = word, let t = w.t, !w.text.trimmingCharacters(in: .whitespaces).isEmpty {
                line?.words.append(LyricWord(t: t / 1000, text: w.text))
            }
            word = nil
        }
        func flushLine() {
            flushWord()
            if let l = line, let t = l.t {
                out.append(LyricLine(t: t / 1000, text: LyricsParse.collapse(l.text), end: l.end.map { $0 / 1000 }, words: l.words))
            }
            line = nil
        }

        for raw in yaml.split(separator: "\n", omittingEmptySubsequences: true) {
            let indent = raw.prefix { $0 == " " }.count
            var body = raw.dropFirst(indent)
            if body.hasPrefix("#") { continue }
            if indent == 0 && !body.hasPrefix("-") {
                if inLines { flushLine() }
                inLines = body.hasPrefix("lines:")
                continue
            }
            guard inLines else { continue }

            var keyIndent = indent
            if body.hasPrefix("- ") {
                body = body.dropFirst(2)
                keyIndent = indent + 2
                if lineDash == nil || indent == lineDash {
                    lineDash = indent
                    flushLine()
                    line = (nil, "", nil, [])
                } else {
                    flushWord()
                    word = (nil, "")
                }
            }
            guard let lineDash, let colon = body.firstIndex(of: ":") else { continue }
            let key = body[..<colon].trimmingCharacters(in: .whitespaces)
            let value = scalar(String(body[body.index(after: colon)...]))
            let isLineField = keyIndent == lineDash + 2
            switch (isLineField, key) {
            case (true, "text"): line?.text = value
            case (true, "start_ms"): line?.t = Double(value)
            case (true, "end_ms"): line?.end = Double(value)
            case (false, "text"): word?.text = value
            case (false, "start_ms"): word?.t = Double(value)
            default: break
            }
        }
        flushLine()
        return out
    }

    /// A YAML scalar: 'single' ('' is a quote), "double" (backslash escapes), or plain.
    static func scalar(_ s: String) -> String {
        let v = s.trimmingCharacters(in: .whitespaces)
        if v.count >= 2, v.hasPrefix("'"), v.hasSuffix("'") {
            return String(v.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
        }
        if v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") {
            return (try? JSONDecoder().decode(String.self, from: Data(v.utf8))) ?? String(v.dropFirst().dropLast())
        }
        return v
    }
}
