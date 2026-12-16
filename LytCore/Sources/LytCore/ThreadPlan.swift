import Foundation

// The message-thread style: which side each lyric line sits on, where a run of bubbles ends (it gets the
// tail), and where a new block starts (it gets a timestamp). Worked out once per song from the lines alone.

public enum ThreadSide: Sendable, Equatable { case left, right }

public struct ThreadPlan: Equatable, Sendable {
    /// Per line. A gap line (empty text) takes the side of the line after it, so a typing bubble shows there.
    public let side: [ThreadSide]
    /// Section number per line; it changes where the thread switches speaker or a block starts.
    public let section: [Int]
    /// The last bubble before the side changes, a gap, or the end: the one drawn with a tail.
    public let endsRun: [Bool]
    /// The first line of the song or the first after an instrumental gap: a timestamp header goes above it.
    public let opensBlock: [Bool]
    /// Lines that come back somewhere else in the song (case and punctuation ignored): the hook.
    public let repeated: [Bool]

    /// Sections longer than this are cut into chunks of `chunk` lines, so a long verse still reads as a back-and-forth.
    static let longest = 8, chunk = 4

    public init(lines: [LyricLine]) {
        let n = lines.count
        let keys = lines.map { Self.key($0.text) }
        var counts: [String: Int] = [:]
        for k in keys where !k.isEmpty { counts[k, default: 0] += 1 }
        let repeated = keys.map { !$0.isEmpty && counts[$0, default: 0] > 1 }

        // 1. blocks: runs of sung lines between gaps (empty lines, or a pause much longer than usual)
        let starts = lines.map(\.t)
        let steps = zip(starts.dropFirst(), starts).map { $0 - $1 }.filter { $0 > 0 }.sorted()
        let typical = steps.isEmpty ? 4 : steps[steps.count / 2]
        var blocks: [[Int]] = [], block: [Int] = []
        for i in 0..<n {
            if lines[i].text.isEmpty {
                if !block.isEmpty { blocks.append(block); block = [] }
                continue
            }
            if let last = block.last, lines[i].t - lines[last].t > max(4, typical * 2.5) {
                blocks.append(block); block = []
            }
            block.append(i)
        }
        if !block.isEmpty { blocks.append(block) }

        // 2. sections: inside a block, split where lines turn from verse to hook or back (runs of 2+ only)
        var sections: [(lines: [Int], hook: Bool)] = []
        for b in blocks {
            var runs: [(lines: [Int], hook: Bool)] = []
            for i in b {
                if let last = runs.last, last.hook == repeated[i] { runs[runs.count - 1].lines.append(i) }
                else { runs.append(([i], repeated[i])) }
            }
            // a lone line of the other kind joins the run before it (or after it, at the start)
            var merged: [(lines: [Int], hook: Bool)] = []
            for r in runs {
                if r.lines.count < 2, !merged.isEmpty { merged[merged.count - 1].lines += r.lines }
                else if let last = merged.last, last.lines.count < 2 { merged[merged.count - 1] = (last.lines + r.lines, r.hook) }
                else { merged.append(r) }
            }
            for r in merged {
                if r.lines.count > Self.longest {
                    stride(from: 0, to: r.lines.count, by: Self.chunk).forEach {
                        sections.append((Array(r.lines[$0..<min($0 + Self.chunk, r.lines.count)]), r.hook))
                    }
                } else {
                    sections.append(r)
                }
            }
        }

        // 3. sides: the hook always on the right, like one voice answering; verses on the left,
        //    a verse straight after a left-hand verse answers from the right
        var side = Array(repeating: ThreadSide.left, count: n)
        var section = Array(repeating: 0, count: n)
        var prev: (side: ThreadSide, hook: Bool)?
        for (k, s) in sections.enumerated() {
            let pick: ThreadSide
            if s.hook { pick = .right }
            else if let p = prev, !p.hook, p.side == .left { pick = .right }
            else { pick = .left }
            for i in s.lines { side[i] = pick; section[i] = k }
            prev = (pick, s.hook)
        }
        // gaps take the next sung line's side and section
        var nextSide = ThreadSide.left, nextSection = sections.count
        for i in stride(from: n - 1, through: 0, by: -1) {
            if lines[i].text.isEmpty { side[i] = nextSide; section[i] = nextSection }
            else { nextSide = side[i]; nextSection = section[i] }
        }

        var endsRun = Array(repeating: false, count: n)
        var opensBlock = Array(repeating: false, count: n)
        let blockStarts = Set(blocks.compactMap(\.first))
        for i in 0..<n where !lines[i].text.isEmpty {
            let j = i + 1
            endsRun[i] = j >= n || lines[j].text.isEmpty || side[j] != side[i] || blockStarts.contains(j)
            opensBlock[i] = blockStarts.contains(i)
        }

        self.side = side
        self.section = section
        self.endsRun = endsRun
        self.opensBlock = opensBlock
        self.repeated = repeated
    }

    /// "Oh, Baby!" and "oh baby" are the same line.
    static func key(_ s: String) -> String {
        s.lowercased()
            .unicodeScalars.filter { CharacterSet.letters.contains($0) || CharacterSet.decimalDigits.contains($0) || $0 == " " }
            .map(String.init).joined()
            .split(separator: " ").joined(separator: " ")
    }
}
