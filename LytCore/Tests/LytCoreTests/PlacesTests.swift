import Testing
@testable import LytCore

private func find(_ line: String, person: Set<String> = []) -> String? {
    PlaceFinder.find(in: line, gazetteer: .builtIn, isPerson: { _, name in person.contains(name) })?.name
}

@Test func findsPlacesNamedInALine() {
    #expect(find("Midnight in Tokyo and the trains are gone") == "Tokyo")
    #expect(find("From Lagos to London, every light is on") == "Lagos", "the first one, reading left to right")
    #expect(find("Driving down to Brooklyn with the windows down") == "Brooklyn")
    #expect(find("nothing here but the rain") == nil)
}

@Test func caseAccentsAndOtherSpellingsDontMatter() {
    #expect(find("we were dancing on the streets of mumbai") == "Mumbai")
    #expect(find("Dilli ki sardi mein tera intezaar") == "Delhi")
    #expect(find("raatan bambai diyan") == "Mumbai")
    #expect(find("summer nights in São Paulo") == "São Paulo")
    #expect(find("summer nights in Sao Paulo") == "São Paulo")
}

@Test func theLongestNameWins() {
    #expect(find("lights of New York City tonight") == "New York")
    #expect(find("cold in Mexico City") == "Mexico City")
}

@Test func namesThatArePeopleOrWordsNeedAPlaceWord() {
    #expect(find("Georgia keeps calling but I won't pick up") == nil)
    #expect(find("I'm going back to Georgia") == "Georgia")
    #expect(find("Chelsea told me not to wait") == nil)
    #expect(find("la la la, sing it again") == nil, "LA only after a place word")
    #expect(find("back in LA with the top down") == "Los Angeles")
    #expect(find("we were kings and queens") == nil)
}

@Test func theTaggerCanStillVetoAPersonAfterAPlaceWord() {
    #expect(find("I wrote a song for Georgia", person: ["georgia"]) == nil)
    #expect(find("I wrote a song for Georgia") == "Georgia")
}

private func song(_ texts: [String]) -> [LyricLine] {
    texts.enumerated().map { LyricLine(t: Double($0.offset) * 2, text: $0.element) }
}

@Test func aNamedPlaceHoldsUntilTheSectionEnds() {
    let lines = song(["walking slow", "midnight in Tokyo", "trains are gone", "", "new verse here", "and it goes on"])
    let plan = MapPlan(lines: lines)
    #expect(!plan.named[0], "before the name, our list")
    #expect(plan.place[1].name == "Tokyo" && plan.named[1])
    #expect(plan.place[2].name == "Tokyo" && plan.named[2], "holds for the rest of the section")
    #expect(!plan.named[4] && plan.place[4].name != "Tokyo", "a new section goes back to our list")
}

@Test func ourPlacesAreTheSameEveryTimeAndChangeBySection() {
    let lines = song(["one line here", "and another", "", "a second verse", "with its own words"])
    let a = MapPlan(lines: lines), b = MapPlan(lines: lines)
    #expect(a == b)
    #expect(a.place[0] != a.place[3])
    #expect(Places.ours.contains(a.place[0]))
}

@Test func readsGeoNamesRows() {
    let rows = [
        "1850147\tTokyo\tTokyo\tTokio,Tōkyō,TYO\t35.6895\t139.69171\tP\tPPLC\tJP\t\t\t\t\t\t8336599",
        "1270397\tHoshiarpur\tHoshiarpur\tHoshyarpur\t31.53\t75.91\t\t\tIN\t\t\t\t\t\t158142",
        "1278710\tAmritsar\tAmritsar\tAmbarsar,ਅੰਮ੍ਰਿਤਸਰ,अमृतसर\t31.62\t74.87\t\t\tIN\t\t\t\t\t\t1092450",
        "2990440\tNice\tNice\tNizza\t43.70\t7.27\t\t\tFR\t\t\t\t\t\t1000000",
        "1273294\tDelhi\tDelhi\tDehli,दिल्ली\t28.65\t77.23\t\t\tIN\t\t\t\t\t\t11034555",
        "4717560\tParis\tParis\t\t33.66\t-95.55\t\t\tUS\t\t\t\t\t\t24782",
        "2988507\tParis\tParis\tPariis\t48.85\t2.35\t\t\tFR\t\t\t\t\t\t2138551",
        "bad row",
    ].joined(separator: "\n")
    let g = Gazetteer.geoNames(rows, countries: ["JP": "Japan"], common: ["nice"])
    #expect(g.names["paris"]?.lat == 48.85, "a shared name goes to the bigger place, whatever the order")
    #expect(g.names["tokyo"]?.area == "Tokyo, Japan")
    #expect(g.names["tokio"]?.name == "Tokyo")
    #expect(g.names["tyo"] == nil, "short other names are left out")
    let find = { (line: String) in PlaceFinder.find(in: line, gazetteer: g)?.name }
    #expect(find("lost in tokyo tonight") == "Tokyo" && find("tokyo lights") == "Tokyo", "a big city's own name matches by itself")
    #expect(find("tokio lights") == nil && find("lights of Tokio") == "Tokyo", "other spellings need a place word")
    #expect(find("hoshiarpur nights") == nil && find("back in Hoshiarpur") == "Hoshiarpur", "so do smaller cities")
    #expect(find("nice to meet you") == nil, "a big city that's an everyday word too")
    #expect(find("ਅੰਮ੍ਰਿਤਸਰ ਦੀ ਰਾਤ") == "Amritsar" && find("अमृतसर की रात") == "Amritsar", "a big city in its own script")
    #expect(find("Hoshiarpur di raat") == "Hoshiarpur", "a place word after it, as Punjabi and Hindi put it")
    #expect(find("दिल्ली की सर्दी") == "Delhi", "a short name in another script isn't too short")
    var built = Gazetteer.builtIn
    built.merge(g)
    #expect(built.names["tokio"] != nil && built.names["tokyo"]?.area == "Japan", "the hand-picked entry wins")
    #expect(!built.ambiguous.contains("tokyo"), "and keeps its own rules")
}

@Test func threadCardsGoWherePlacesAreNamed() {
    let texts = ["first line here", "midnight in Tokyo", "tokyo lights again", "still walking", "ever after", "",
                 "back to London", "and on", "and on"]
    let lines = texts.enumerated().map { LyricLine(t: Double($0.offset) * 3, text: $0.element) }
    let cards = MapPlan(lines: lines).cards(lines: lines, thread: ThreadPlan(lines: lines))
    #expect(cards[1], "the line that names a place")
    #expect(!cards[2], "not again so soon")
    #expect(cards[6], "a new place further on")
    #expect(cards.filter { $0 }.count == 2)
}

@Test func threadCardsOpenBlocksWhenNoPlaceIsNamed() {
    let texts = ["one line", "two line", "three", "", "four line", "five line", "five more", "", "six"]
    let lines = texts.enumerated().map { LyricLine(t: Double($0.offset) * 3, text: $0.element) }
    let thread = ThreadPlan(lines: lines)
    let cards = MapPlan(lines: lines).cards(lines: lines, thread: thread)
    #expect(cards[0] && cards[4] && cards[8], "each block's first line")
    #expect(cards.enumerated().allSatisfy { !$0.element || thread.opensBlock[$0.offset] })
    #expect(!cards[3] && !cards[7], "never a gap")
}
