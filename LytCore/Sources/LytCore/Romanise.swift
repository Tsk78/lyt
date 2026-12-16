import Foundation

/// Hindi in Devanagari, written the way people type it in Latin letters ("ज़मीन से उठा के" → "zamin se utha ke").
/// Not a scholarly transliteration: no accents, long vowels mostly written short (मेरा → mera, जानी → jani), and the
/// unwritten "a" dropped where Hindi speakers drop it (कहना → kahna, जिंदगानी → jindgani, रब → rab).
public enum Romanise {
    /// Whether the text has any Devanagari in it.
    public static func hasDevanagari(_ s: String) -> Bool {
        s.unicodeScalars.contains { isDevanagari($0) }
    }

    /// The text with every run of Devanagari romanised; everything else is kept as it is. A line that started in
    /// Devanagari starts with a capital.
    public static func hindi(_ s: String, capitalise: Bool = false) -> String {
        var out = ""
        var run: [Unicode.Scalar] = []
        func flush() {
            guard !run.isEmpty else { return }
            out += word(run)
            run = []
        }
        for u in s.unicodeScalars {
            if isDevanagari(u) && !(0x0964...0x096F).contains(u.value) {
                run.append(u)
            } else {
                flush()
                switch u.value {
                case 0x0964, 0x0965: out += "." // danda
                case 0x0966...0x096F: out += String(u.value - 0x0966)
                default: out.unicodeScalars.append(u)
                }
            }
        }
        flush()
        if capitalise, hasDevanagari(s), let first = out.first, first.isLowercase {
            out = first.uppercased() + out.dropFirst()
        }
        return out
    }

    /// A lyric line and its words in Latin letters, keeping their timing; unchanged when it has no Devanagari.
    public static func line(_ l: LyricLine) -> LyricLine {
        guard hasDevanagari(l.text) else { return l }
        var r = l
        r.text = hindi(l.text, capitalise: true)
        r.words = l.words.enumerated().map { j, w in
            var w = w
            w.text = hindi(w.text, capitalise: j == 0)
            return w
        }
        return r
    }

    /// The words of a line in a loose form for comparing two versions of the same lyrics, which spell Hindi in
    /// Latin letters differently: Devanagari romanised, then long vowels folded (jaan/jan, ee/i, oo/u), a nasal n
    /// at the end dropped (donon/dono, hain/hai), w/v, z/j, q/k and ph/f made one, and doubled letters single.
    public static func looseWords(_ s: String) -> [String] {
        let latin = hasDevanagari(s) ? hindi(s) : s
        let base = latin.lowercased().folding(options: .diacriticInsensitive, locale: nil)
        return base.split { !$0.isLetter && !$0.isNumber }.map { w in
            var w = String(w)
            for (from, to) in [("aa", "a"), ("ee", "i"), ("oo", "u"), ("ph", "f"), ("w", "v"), ("z", "j"), ("q", "k")] {
                w = w.replacingOccurrences(of: from, with: to)
            }
            var out = ""
            for c in w where out.last != c { out.append(c) }
            if out.count > 3, out.hasSuffix("n"), let v = out.dropLast().last, "aeiou".contains(v) { out.removeLast() }
            return out
        }
    }

    static func isDevanagari(_ u: Unicode.Scalar) -> Bool { (0x0900...0x097F).contains(u.value) }

    // MARK: - one word

    private struct Syllable {
        var consonant: String
        /// nil: the unwritten "a" (which may be dropped); "": none (a virama); else the written vowel.
        var vowel: String?
        var nasal = ""
        var dropped = false
        var hasVowel: Bool { !dropped && vowel != "" }
    }

    private static let consonants: [UInt32: String] = [
        0x0915: "k", 0x0916: "kh", 0x0917: "g", 0x0918: "gh", 0x0919: "n",
        0x091A: "ch", 0x091B: "chh", 0x091C: "j", 0x091D: "jh", 0x091E: "n",
        0x091F: "t", 0x0920: "th", 0x0921: "d", 0x0922: "dh", 0x0923: "n",
        0x0924: "t", 0x0925: "th", 0x0926: "d", 0x0927: "dh", 0x0928: "n",
        0x092A: "p", 0x092B: "ph", 0x092C: "b", 0x092D: "bh", 0x092E: "m",
        0x092F: "y", 0x0930: "r", 0x0932: "l", 0x0935: "v",
        0x0936: "sh", 0x0937: "sh", 0x0938: "s", 0x0939: "h",
        // with a nukta, precomposed
        0x0958: "q", 0x0959: "kh", 0x095A: "gh", 0x095B: "z", 0x095C: "r", 0x095D: "rh", 0x095E: "f", 0x095F: "y",
    ]
    /// A consonant followed by a nukta (़).
    private static let withNukta: [String: String] = ["k": "q", "kh": "kh", "g": "gh", "j": "z", "d": "r", "dh": "rh", "ph": "f"]

    private static let signs: [UInt32: String] = [
        0x093E: "a", 0x093F: "i", 0x0940: "i", 0x0941: "u", 0x0942: "u", 0x0943: "ri",
        0x0947: "e", 0x0948: "ai", 0x094B: "o", 0x094C: "au", 0x0945: "e", 0x0949: "o",
    ]
    private static let vowels: [UInt32: String] = [
        0x0905: "a", 0x0906: "aa", 0x0907: "i", 0x0908: "ee", 0x0909: "u", 0x090A: "oo", 0x090B: "ri",
        0x090F: "e", 0x0910: "ai", 0x0913: "o", 0x0914: "au", 0x0911: "o", 0x090D: "e",
    ]

    private static func word(_ scalars: [Unicode.Scalar]) -> String {
        var syl: [Syllable] = []
        for u in scalars {
            let v = u.value
            if v == 0x091E, let last = syl.last, last.consonant == "j", last.vowel == "" {
                // ज्ञ is said "gy" (ज्ञान → gyan)
                syl[syl.count - 1] = Syllable(consonant: "gy", vowel: nil)
            } else if let c = consonants[v] {
                syl.append(Syllable(consonant: c, vowel: nil))
            } else if v == 0x093C, let last = syl.last, last.vowel == nil, let n = withNukta[last.consonant] {
                syl[syl.count - 1].consonant = n
            } else if let s = signs[v], !syl.isEmpty, syl[syl.count - 1].vowel == nil {
                syl[syl.count - 1].vowel = s
            } else if v == 0x094D, !syl.isEmpty {
                syl[syl.count - 1].vowel = ""
            } else if let s = vowels[v] {
                syl.append(Syllable(consonant: "", vowel: s))
            } else if v == 0x0902 || v == 0x0901, !syl.isEmpty {
                syl[syl.count - 1].nasal = "n"
            } else if v == 0x0903, !syl.isEmpty {
                syl[syl.count - 1].nasal += "h"
            }
        }
        guard !syl.isEmpty else { return "" }
        // the unwritten "a" goes at the end of a word of more than one syllable (रब → rab)…
        if syl.count > 1, syl[syl.count - 1].vowel == nil, syl[syl.count - 1].nasal.isEmpty {
            syl[syl.count - 1].dropped = true
        }
        // …and between a vowel and a consonant that has one (कहना → kahna), from the end backwards
        if syl.count > 2 {
            for i in stride(from: syl.count - 2, through: 1, by: -1)
            where syl[i].vowel == nil && syl[i].nasal.isEmpty && !syl[i].consonant.isEmpty
                && syl[i - 1].hasVowel && syl[i + 1].hasVowel && !syl[i + 1].consonant.isEmpty {
                syl[i].dropped = true
            }
        }
        var out = ""
        for (i, s) in syl.enumerated() {
            out += s.consonant
            if !s.dropped { out += s.vowel ?? "a" }
            // ं before p, b or m is "m" (अंबर → ambar)
            if !s.nasal.isEmpty {
                let next = i + 1 < syl.count ? syl[i + 1].consonant : ""
                out += s.nasal == "n" && ["p", "ph", "b", "bh", "m"].contains(next) ? "m" : s.nasal
            }
        }
        return out
    }
}
