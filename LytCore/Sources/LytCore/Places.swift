import Foundation

// Places for the map lyric style: find a place a lyric line names ("Midnight in Tokyo", "Dilli ki sardi"),
// and when a song names none, give each section a place from our own short list.

public struct Place: Equatable, Hashable, Sendable {
    public var name: String
    /// Where it is, shown under the lyric: "Tokyo, Japan".
    public var area: String
    public var lat: Double
    public var lon: Double
    /// How close the map comes: a street corner, a district or a whole city.
    public var scale: Scale

    public enum Scale: Sendable { case spot, district, city, region }

    public init(_ name: String, _ area: String, _ lat: Double, _ lon: Double, _ scale: Scale = .city) {
        self.name = name; self.area = area; self.lat = lat; self.lon = lon; self.scale = scale
    }

    /// Camera distance in metres for this kind of place.
    public var distance: Double {
        switch scale {
        case .spot: 700
        case .district: 1800
        case .city: 4500
        case .region: 60000
        }
    }
}

/// Place names to look for, each with its other spellings (Dilli for Delhi, Bombay for Mumbai).
public struct Gazetteer: Sendable {
    /// Normalised name (lower case, no accents, single spaces) → place.
    public private(set) var names: [String: Place] = [:]
    /// Names that are also ordinary words or people's names (Georgia, Chelsea, Jordan): these only count right
    /// after a place word ("back to Georgia", "streets of Chelsea") and when the line doesn't read them as a person.
    public private(set) var ambiguous: Set<String> = []
    /// The longest name in words, so the search knows how far to look.
    public private(set) var longest = 1

    public init() {}

    public mutating func add(_ place: Place, also: [String] = [], ambiguous: Bool = false) {
        for n in [place.name] + also {
            let k = PlaceFinder.normalise(n)
            guard !k.isEmpty, names[k] == nil else { continue }
            names[k] = place
            if ambiguous || Self.commonWords.contains(k) || (Self.isLatin(k) && k.filter(\.isLetter).count < 4) { self.ambiguous.insert(k) }
            longest = max(longest, k.split(separator: " ").count)
        }
    }

    /// Written in Latin letters (where short names like "LA" collide with sung syllables); other scripts don't.
    static func isLatin(_ s: String) -> Bool { s.unicodeScalars.contains { $0.value < 0x250 && CharacterSet.letters.contains($0) } }

    /// Names that would match too often in lyrics as ordinary words or first names.
    public static let commonWords: Set<String> = [
        "georgia", "chelsea", "jordan", "phoenix", "nice", "reading", "bath", "mobile", "victoria", "florence",
        "dallas", "austin", "orlando", "eugene", "regina", "jersey", "york", "eden", "hope", "home", "bay", "soho",
        "venus", "mars", "dover", "sydney", "kent", "darwin", "lincoln", "salem", "troy", "memphis", "aurora",
        "savannah", "charlotte", "madison", "jackson", "houston", "hamilton", "wellington", "washington", "paris",
        "queens", "the six", "the 6ix", "the a", "rio", "lima", "surrey", "kingston", "cali",
    ]

    /// GeoNames' cities file (tab-separated: id, name, ascii name, other names, lat, lon, …, country code at 8,
    /// population at 14). Being careful with a list this big: a city's own name matches by itself only for cities
    /// of `freeAbove` people or more and only when it isn't an everyday word (`common`); everything else (smaller
    /// cities, every other spelling) needs a place word before it ("back in Hoshiarpur"). Other names shorter than
    /// 4 letters are left out, so "la la la" never lands anywhere.
    public static func geoNames(_ tsv: String, countries: [String: String] = [:], freeAbove: Int = 1_000_000,
                                common: Set<String> = []) -> Gazetteer {
        var g = Gazetteer()
        // biggest first, so a name two places share goes to the bigger one (Paris, France before Paris, Texas)
        var rows: [(f: [Substring], population: Int)] = []
        for line in tsv.split(separator: "\n") {
            let f = line.split(separator: "\t", omittingEmptySubsequences: false)
            guard f.count > 8 else { continue }
            rows.append((f, f.count > 14 ? Int(f[14]) ?? 0 : 0))
        }
        rows.sort { $0.population > $1.population }
        for (f, population) in rows {
            guard let lat = Double(f[4]), let lon = Double(f[5]) else { continue }
            let name = String(f[1]), cc = String(f[8])
            let place = Place(name, countries[cc].map { "\(name), \($0)" } ?? name, lat, lon)
            let own = [name, String(f[2])]
            let free = population >= freeAbove && !own.contains { common.contains(PlaceFinder.normalise($0)) }
            g.add(place, also: [String(f[2])], ambiguous: !free)
            // other spellings need a place word, except a big city's name in another script (दिल्ली, ਅੰਮ੍ਰਿਤਸਰ), which
            // can't be an English word
            let others = f[3].split(separator: ",").map(String.init).filter { !Gazetteer.isLatin($0) || $0.count >= 4 }
            let script = others.filter { name in !name.unicodeScalars.contains { $0.value < 0x250 } }
            if population >= freeAbove { g.add(place, also: script, ambiguous: false) }
            g.add(place, also: others, ambiguous: true)
        }
        return g
    }

    /// Adds every name from `other` that isn't here yet (the hand-picked list wins over a big download).
    public mutating func merge(_ other: Gazetteer) {
        for (k, p) in other.names where names[k] == nil {
            names[k] = p
            if other.ambiguous.contains(k) { ambiguous.insert(k) }
            longest = max(longest, k.split(separator: " ").count)
        }
    }
}

public enum PlaceFinder {
    /// Words that put a place after them: "in Tokyo", "back to Georgia", "streets of Chelsea".
    static let placeWords: Set<String> = [
        "in", "to", "from", "at", "through", "across", "near", "of", "into", "outside", "around", "for", "leaving",
    ]

    /// Words that come after a place in Hindi, Punjabi and Urdu lines: "Dilli ki sardi", "Ludhiane vich", "ਅੰਮ੍ਰਿਤਸਰ ਦੀ".
    static let afterWords: Set<String> = Set([
        "ki", "ka", "ke", "di", "da", "de", "mein", "main", "vich", "wich", "ch", "se", "ton", "nu",
        "की", "का", "के", "में", "से", "ਦੀ", "ਦਾ", "ਦੇ", "ਵਿੱਚ", "ਚ", "ਤੋਂ",
    ].map(normalise))

    /// The first place the line names, reading left to right, longest name first ("New York" before "York").
    /// `isPerson(line, name)` says whether the line uses a name as a person (from the system's name tagger).
    public static func find(in line: String, gazetteer g: Gazetteer, isPerson: (String, String) -> Bool = { _, _ in false }) -> Place? {
        let words = normalise(line).split(separator: " ").map(String.init)
        var i = 0
        while i < words.count {
            for n in stride(from: min(g.longest, words.count - i), through: 1, by: -1) {
                let key = words[i..<(i + n)].joined(separator: " ")
                guard let place = g.names[key] else { continue }
                if g.ambiguous.contains(key) {
                    let before = i > 0 && placeWords.contains(words[i - 1])
                    let after = i + n < words.count && afterWords.contains(words[i + n])
                    guard before || after, !isPerson(line, key) else { continue }
                }
                return place
            }
            i += 1
        }
        return nil
    }

    /// Lower case, accents folded, punctuation dropped (apostrophes kept inside words), single spaces.
    public static func normalise(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US")).lowercased()
        var out = ""
        for ch in folded {
            if ch.isLetter || ch.isNumber || ch == "'" { out.append(ch) } else { out.append(" ") }
        }
        return out.split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "'")) }
            .filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// The place for every lyric line: a place a line names holds until its section ends; any other section gets a
/// place from our own list, picked by the song and the section so the same song always goes to the same places.
public struct MapPlan: Equatable, Sendable {
    public let place: [Place]
    /// The line named this place itself (shown as such), rather than our list choosing it.
    public let named: [Bool]
    /// This very line names its place (not one held from earlier in the section).
    public let mentioned: [Bool]

    public init(lines: [LyricLine], gazetteer: Gazetteer = .builtIn, ours: [Place] = Places.ours,
                isPerson: (String, String) -> Bool = { _, _ in false }) {
        let sections = ThreadPlan(lines: lines).section
        let seed = Int(PlaceFinder.normalise(lines.first(where: { !$0.text.isEmpty })?.text ?? "").utf8
            .reduce(UInt32(2166136261)) { ($0 ^ UInt32($1)) &* 16777619 } % 997)
        var place: [Place] = [], named: [Bool] = [], mentioned: [Bool] = []
        var held: (section: Int, place: Place)?
        for (i, l) in lines.enumerated() {
            let s = i < sections.count ? sections[i] : 0
            if let found = l.text.isEmpty ? nil : PlaceFinder.find(in: l.text, gazetteer: gazetteer, isPerson: isPerson) {
                held = (s, found)
                place.append(found); named.append(true); mentioned.append(true)
            } else if let h = held, h.section == s {
                place.append(h.place); named.append(true); mentioned.append(false)
            } else {
                held = nil
                place.append(ours.isEmpty ? Place("Somewhere", "", 0, 0) : ours[(seed + s) % ours.count])
                named.append(false); mentioned.append(false)
            }
        }
        self.place = place
        self.named = named
        self.mentioned = mentioned
    }

    /// Which lines the message thread shows as location cards. A line that names a place gets one; a song that names
    /// none gets one at the start of each block (the line under a "Today" header) with a place from our list. Never
    /// a gap, and never within `spacing` lines after another card, so cards stay a surprise rather than the thread.
    public func cards(lines: [LyricLine], thread: ThreadPlan, spacing: Int = 3) -> [Bool] {
        let n = min(lines.count, thread.opensBlock.count, mentioned.count)
        let anyNamed = mentioned.prefix(n).contains(true)
        var out = Array(repeating: false, count: lines.count)
        var last = -spacing - 1
        for i in 0..<n where !lines[i].text.isEmpty && i - last > spacing {
            if anyNamed ? mentioned[i] : thread.opensBlock[i] { out[i] = true; last = i }
        }
        return out
    }
}
