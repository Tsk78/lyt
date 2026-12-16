import Foundation

/// The light's Lyrics animation, worked out from the lyrics' timing alone:
/// - every sung word sends a soft ripple along the screen's edge, words alternating clockwise and anticlockwise, all
///   the ripples of one sung section starting from the same one of eight spots (the screen's corners and the middles
///   of its edges); each new section, after the singing stops, starts from the next spot clockwise. A line's last word
///   sends a stronger one, as the line lands;
/// - over each sung line the light slowly breathes in, and lets the breath out after the line's last word;
/// - while someone is singing the light takes on the voice's colour, which drains away in the instrumental gaps.
/// It depends only on the lyrics, so a song looks the same every time.
public enum WordPulse {
    public struct Wave: Equatable, Sendable {
        /// Seconds since the word was sung.
        public var age: Double
        /// 0...1: how bright the ripple is when it sets off.
        public var strength: Double
        /// Which of the `spots` it starts from.
        public var spot: Int
        /// +1 clockwise, -1 anticlockwise.
        public var direction: Double
        /// How far round the edge it travels in its life, as a fraction of the whole way round.
        public var span: Double
    }

    /// How long a ripple rolls, and the most that run at once.
    public static let life = 2.2
    public static let most = 4
    /// Words sung closer together than this send one ripple between them (fast verses would otherwise flicker).
    public static let mergeWithin = 0.15
    /// A pause between lines longer than this ends a section, as an empty (instrumental) line does.
    public static let sectionPause = 6.0
    /// A breath takes at least this long to fill, so short lines don't pump the light.
    public static let shortestBreath = 1.2
    /// How long the breath takes to let out after a line's last word, and to ease in at its start.
    public static let breathOut = 1.0
    static let breathIn = 0.25
    /// After a line's last word, how long the voice still counts as singing (unless the next line follows on).
    static let singingTail = 1.0

    /// The ripples running at lyric time `t` (the lyrics' own clock), newest first; empty while nothing is being sung.
    public static func waves(_ lines: [LyricLine], at t: Double) -> [Wave] {
        let i = LyricsTime.lineAt(lines, t)
        guard i >= 0 else { return [] }
        var out: [Wave] = []
        let first = max(0, i - 2)
        var section = self.section(of: first, in: lines)
        // this line's words and the two lines before (their ripples can still be rolling)
        for k in first...i {
            if k > first, breaks(before: k, in: lines) { section += 1 }
            let words = lines[k].words
            var kept: Int?  // the word whose ripple the following close ones join
            for (j, w) in words.enumerated() where w.t <= t {
                let last = j == words.count - 1
                if let p = kept, w.t - words[p].t < mergeWithin {
                    // merged into the ripple before; a line's last word still lands it hard
                    if last, let n = out.lastIndex(where: { abs($0.age - (t - words[p].t)) < 1e-9 }) { out[n].strength = 1 }
                    continue
                }
                kept = j
                guard t - w.t < life else { continue }
                out.append(wave(section: section, line: k, word: j, of: words.count, age: t - w.t))
            }
        }
        return Array(out.sorted { $0.age < $1.age }.prefix(most))
    }

    /// 0...1: how far the light has breathed in at lyric time `t`. It fills over each sung line (taking at least
    /// `shortestBreath`), and empties over `breathOut` after the line's last word.
    public static func breath(_ lines: [LyricLine], at t: Double) -> Double {
        let i = LyricsTime.lineAt(lines, t)
        guard i >= 0 else { return 0 }
        var best = 0.0
        for k in max(0, i - 1)...i {
            guard let start = lines[k].words.first?.t, let end = lines[k].words.last?.t, t >= start else { continue }
            let length = max(end - start, shortestBreath)
            func filled(_ at: Double) -> Double {
                let x = min(1, (at - start) / length)
                let ease = min(1, (at - start) / breathIn)
                return x * ease
            }
            let v = t <= end ? filled(t) : filled(end) * max(0, 1 - (t - end) / breathOut)
            best = max(best, v)
        }
        return best
    }

    /// Whether someone is singing at lyric time `t`: inside a sung line, a moment after its last word, or between two
    /// lines of the same section.
    public static func singing(_ lines: [LyricLine], at t: Double) -> Bool {
        let i = LyricsTime.lineAt(lines, t)
        guard i >= 0, let start = lines[i].words.first?.t, let end = lines[i].words.last?.t, t >= start else { return false }
        if t <= end + singingTail { return true }
        return i + 1 < lines.count && !lines[i + 1].text.isEmpty && !breaks(before: i + 1, in: lines)
    }

    /// Which spot the current (or last) sung section's ripples start from; nil before the first line.
    public static func spot(_ lines: [LyricLine], at t: Double) -> Int? {
        let i = LyricsTime.lineAt(lines, t)
        guard i >= 0 else { return nil }
        return spot(section: section(of: i, in: lines))
    }

    /// How many spots the ripples can start from: clockwise from the top centre, the top-right corner, the right
    /// edge's middle, the bottom-right corner, and so on.
    public static let spots = 8

    /// Where spot `n` is on a screen `width` × `height`, as a fraction of the way round clockwise from the top centre,
    /// seen from the screen's centre (the way the light measures its edge).
    public static func around(spot n: Int, width: Double, height: Double) -> Double {
        let corner = atan2(width, height) / (2 * .pi)   // the top-right corner
        let at = [0, corner, 0.25, 0.5 - corner, 0.5, 0.5 + corner, 0.75, 1 - corner]
        return at[((n % spots) + spots) % spots]
    }

    /// Which sung section line `k` is in: how many breaks come before it.
    static func section(of k: Int, in lines: [LyricLine]) -> Int {
        guard k > 0 else { return 0 }
        return (1...k).reduce(0) { $0 + (breaks(before: $1, in: lines) ? 1 : 0) }
    }

    /// Whether the singing stopped just before line `k`: an empty line before it, or a long pause.
    static func breaks(before k: Int, in lines: [LyricLine]) -> Bool {
        guard k > 0, !lines[k].text.isEmpty else { return false }
        return lines[k - 1].text.isEmpty || lines[k].t - lines[k - 1].t > sectionPause
    }

    /// Each new section starts one spot further round, clockwise.
    static func spot(section: Int) -> Int { section % spots }

    static func wave(section: Int, line: Int, word: Int, of count: Int, age: Double) -> Wave {
        let n = Double(line * 37 + word)
        let last = word == count - 1
        return Wave(age: age,
                    strength: last ? 1 : 0.7,
                    spot: spot(section: section),
                    direction: word % 2 == 0 ? 1 : -1,
                    span: 0.28 + 0.12 * ((n * 0.381966).truncatingRemainder(dividingBy: 1)) + (last ? 0.05 : 0))
    }
}
