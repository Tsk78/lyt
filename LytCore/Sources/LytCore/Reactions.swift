import Foundation

// Reactions: the Thread style reacts to what's sung ("break your heart" → a heart that breaks). This finds them:
// a table of phrases matched word by word, so a reaction lands on the word that triggers it. Every match counts;
// the Thread style shows each as an emoji right after its word. Worked out once per song from the lines alone.

public enum ReactionKind: String, CaseIterable, Sendable {
    /// A broken heart.
    case heartbreak
    /// A heart beats twice.
    case heartbeat
    /// Small hearts float up.
    case hearts
    /// A tear rolls down.
    case tear
    /// A flame flickers.
    case flame
    /// Drops fall.
    case rain
    /// Little stars twinkle.
    case sparkle
    /// Lips pop.
    case kiss
    /// A phone rings.
    case phone
    /// The bubble does a little hop.
    case bounce
}

public struct Reaction: Equatable, Sendable {
    public let line: Int
    /// Index into the line's words (or 0 for a line without word timing): the emoji follows this word.
    public let word: Int
    public let kind: ReactionKind
    /// When the word is sung, in song seconds.
    public let t: Double
    public init(line: Int, word: Int, kind: ReactionKind, t: Double) {
        self.line = line; self.word = word; self.kind = kind; self.t = t
    }
}

public extension ReactionKind {
    /// The emoji shown after the word.
    var emoji: String {
        switch self {
        case .heartbreak: "💔"
        case .heartbeat: "❤️"
        case .hearts: "💕"
        case .tear: "😢"
        case .flame: "🔥"
        case .rain: "🌧️"
        case .sparkle: "✨"
        case .kiss: "💋"
        case .phone: "📞"
        case .bounce: "💃"
        }
    }
}

public struct ReactionPlan: Equatable, Sendable {
    /// Every match in the song, in order.
    public let reactions: [Reaction]
    private let byLine: [Int: [Reaction]]

    /// `forcing` (for checks): that kind after the last word of every line.
    public init(lines: [LyricLine], forcing: ReactionKind? = nil) {
        var out: [Reaction] = []
        for (i, line) in lines.enumerated() {
            // an instrumental gap never reacts
            guard !line.text.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
            let words = line.words.isEmpty ? [LyricWord(t: line.t, text: line.text)] : line.words
            let hits = forcing.map { [(word: words.count - 1, kind: $0)] } ?? Self.matches(in: words)
            // two phrases ending on the same word (rare) show one emoji
            var seen = Set<Int>()
            for h in hits where seen.insert(h.word).inserted {
                out.append(Reaction(line: i, word: h.word, kind: h.kind, t: words[h.word].t))
            }
        }
        reactions = out
        byLine = Dictionary(grouping: out, by: \.line)
    }

    /// The line's reactions, in word order.
    public func at(line: Int) -> [Reaction] { byLine[line] ?? [] }

    public static func == (a: ReactionPlan, b: ReactionPlan) -> Bool { a.reactions == b.reactions }

    // MARK: - finding phrases

    /// Every phrase found in the words, left to right, each landing on the word holding its last token.
    /// The longest phrase at a spot wins, so "break my heart" is a heart breaking, not a heartbeat.
    static func matches(in words: [LyricWord]) -> [(word: Int, kind: ReactionKind)] {
        var tokens: [(text: String, word: Int)] = []
        for (j, w) in words.enumerated() { for tok in tokenize(w.text) { tokens.append((tok, j)) } }
        var out: [(word: Int, kind: ReactionKind)] = []
        var k = 0
        while k < tokens.count {
            var matched = false
            for p in phrases where k + p.tokens.count <= tokens.count {
                if zip(p.tokens, tokens[k...]).allSatisfy({ $0 == $1.text }) {
                    let end = k + p.tokens.count - 1
                    out.append((tokens[end].word, p.kind))
                    k = end + 1
                    matched = true
                    break
                }
            }
            if !matched { k += 1 }
        }
        return out
    }

    /// Lower-cased whole words: letters (with their marks, for Devanagari and Gurmukhi) and digits; apostrophes
    /// are dropped inside a word ("lovin'" → "lovin"), everything else splits.
    static func tokenize(_ s: String) -> [String] {
        var out: [String] = [], cur = ""
        for u in s.precomposedStringWithCanonicalMapping.lowercased().unicodeScalars {
            if CharacterSet.letters.contains(u) || CharacterSet.decimalDigits.contains(u) { cur.unicodeScalars.append(u) }
            else if u == "'" || u == "\u{2019}" || u == "`" { continue }
            else if !cur.isEmpty { out.append(cur); cur = "" }
        }
        if !cur.isEmpty { out.append(cur) }
        return out
    }

    /// The phrase table, longest phrases first so they win at a spot. English, plus Hindi and Punjabi as lyrics
    /// write them: romanised the usual ways, and in Devanagari and Gurmukhi.
    static let phrases: [(tokens: [String], kind: ReactionKind)] = {
        var table: [(String, ReactionKind)] = []
        func add(_ kind: ReactionKind, _ list: String) {
            for p in list.split(separator: ",") { table.append((String(p).trimmingCharacters(in: .whitespaces), kind)) }
        }
        add(.heartbreak, """
            break my heart, break your heart, break his heart, break her heart, break our hearts, break the heart,
            breaking my heart, breaking your heart, breaks my heart, breaks your heart, broke my heart, broke your heart,
            broken heart, broken hearts, heart breaks, heart broke, heart is breaking, heart is broken,
            heartbreak, heartbreaks, heartbreaker, heartbreaking, heartbroken, broken,
            dil toota, dil tuta, dil tod, dil todna, dil tod ke, dil todke, toota dil, tuta dil, dil tutteya, dil tuteya,
            टूटा दिल, दिल टूटा, दिल तोड़, ਦਿਲ ਟੁੱਟਿਆ, ਟੁੱਟਿਆ ਦਿਲ
            """)
        add(.hearts, """
            love you, loving you, lovin you, luv you, love ya, pyaar, pyar, pyaara, pyaari, pyara, pyari,
            ishq, ishqa, ishqan, mohabbat, mohabbatein, muhabbat, प्यार, इश्क, इश्क़, मोहब्बत, ਪਿਆਰ, ਇਸ਼ਕ
            """)
        add(.heartbeat, """
            heart, hearts, heartbeat, heartbeats, dil, dilon, dila, dildaar, दिल, ਦਿਲ
            """)
        add(.tear, """
            cry, cries, crying, cried, tears, teardrop, teardrops, aansu, aansoo, ansu, aasu, aansuon, hanju, hanjhu,
            आँसू, आंसू, ਹੰਝੂ
            """)
        add(.flame, """
            fire, fires, burn, burns, burning, burned, burnt, flame, flames, aag, आग, ਅੱਗ
            """)
        add(.rain, """
            rain, rains, raining, rainy, rained, baarish, barish, baarishon, barsaat, barsat, sawan, saawan,
            बारिश, बरसात, ਮੀਂਹ, ਬਾਰਿਸ਼
            """)
        add(.sparkle, """
            stars, star, starlight, sky, skies, sitaare, sitare, sitaara, sitara, taare, taara, taaron, tare,
            aasmaan, asmaan, aasman, falak, सितारे, तारे, आसमान, ਤਾਰੇ, ਅਸਮਾਨ
            """)
        add(.kiss, """
            kiss, kisses, kissing, kissed, chumma, चुम्मा
            """)
        add(.phone, """
            call me, calling me, phone, phones, telephone, cellphone, hotline, फ़ोन, फोन, ਫ਼ੋਨ, ਫੋਨ
            """)
        add(.bounce, """
            dance, dances, dancing, danced, dancer, nach, naach, nachna, nachle, nache, nacho, nachdi, nachde,
            naache, naacho, thumka, bhangra, नाच, नाचे, नाचो, ਨੱਚ, ਨੱਚਦੀ, ਨੱਚਦੇ
            """)
        return table
            .map { (tokens: tokenize($0.0), kind: $0.1) }
            .filter { !$0.tokens.isEmpty }
            .enumerated()
            .sorted { $0.element.tokens.count != $1.element.tokens.count ? $0.element.tokens.count > $1.element.tokens.count : $0.offset < $1.offset }
            .map(\.element)
    }()
}
