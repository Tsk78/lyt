import LytCore

/// A layout choice that holds for a whole section of the song and changes at each instrumental gap, the same for the
/// same song every time. `salt` keeps one style's choices apart from another's; a section never repeats the layout of
/// the one before it.
enum SectionLayout {
    static func pick(_ lines: [LyricLine], index: Int, salt: UInt64, of n: Int) -> Int {
        guard n > 1 else { return 0 }
        let section = (0..<max(0, min(index, lines.count))).filter { lines[$0].text.isEmpty }.count
        var last = -1, out = 0
        for s in 0...section {
            var x = UInt64(s) &* 0x9E3779B97F4A7C15 &+ salt &* 0xBF58476D1CE4E5B9
            x ^= x >> 31; x &*= 0x94D049BB133111EB; x ^= x >> 29
            out = Int(x % UInt64(n))
            if out == last { out = (out + 1) % n }
            last = out
        }
        return out
    }
}
