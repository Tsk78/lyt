import Foundation
import Testing
@testable import LytCore

private let lines = LyricsTime.withWords([LyricLine(t: 10, text: "hold on to the glow"), LyricLine(t: 20, text: "")])

@Test func eachSungWordSendsAWave() {
    let words = lines[0].words
    let w = WordPulse.waves(lines, at: words[2].t + 0.05)
    #expect(w.count == 3, "one per word sung in the last \(WordPulse.life) s")
    #expect(w.first?.age ?? 1 < 0.06, "newest first")
    #expect(w.allSatisfy { $0.strength == 0.7 }, "ordinary words")
}

@Test func aSectionKeepsOneStartAndTheNextMovesOn() throws {
    let song = LyricsTime.withWords([
        LyricLine(t: 10, text: "hold on to the glow"), LyricLine(t: 13, text: "don't let it go"),
        LyricLine(t: 16, text: ""),                                // instrumental
        LyricLine(t: 24, text: "paper lanterns"), LyricLine(t: 40, text: "on the water"), // a long pause between
        LyricLine(t: 50, text: "")])
    func starts(_ line: Int) -> Set<Int> {
        let w = song[line].words
        return Set(WordPulse.waves(song, at: w[w.count - 1].t + 0.01).map(\.spot))
    }
    let verse = song[1].words
    let across = WordPulse.waves(song, at: verse[1].t + 0.01)
    #expect(Set(across.map(\.spot)).count == 1, "every ripple in a section starts from one place, across lines")
    #expect(Set(across.map(\.direction)).count == 2, "spreading both ways")
    let a = try #require(starts(0).first), b = try #require(starts(3).first), c = try #require(starts(4).first)
    #expect(a != b, "after an instrumental gap the start moves")
    #expect(b != c, "after a long pause too")
    #expect(b == (a + 1) % WordPulse.spots && c == (b + 1) % WordPulse.spots, "one spot further round each time")
}

@Test func theLastWordSendsTheStrongestWave() throws {
    let last = try #require(lines[0].words.last)
    #expect(WordPulse.waves(lines, at: last.t + 0.1).first?.strength == 1)
}

@Test func wavesEndAndPausesAreQuiet() {
    let last = lines[0].words.last!.t
    #expect(WordPulse.waves(lines, at: last + WordPulse.life + 0.01).isEmpty, "a wave ends")
    #expect(WordPulse.waves(lines, at: 5).isEmpty, "before the first line")
    #expect(WordPulse.waves(lines, at: 25).isEmpty, "an instrumental gap")
}

@Test func wordsSungCloseTogetherShareARipple() throws {
    let fast = [LyricLine(t: 10, text: "a b c", words: [LyricWord(t: 10, text: "a "), LyricWord(t: 10.1, text: "b "), LyricWord(t: 10.6, text: "c")]),
                LyricLine(t: 20, text: "")]
    let w = WordPulse.waves(fast, at: 10.7)
    #expect(w.count == 2, "a and b merged, c on its own")
    let late = [LyricLine(t: 10, text: "a b", words: [LyricWord(t: 10, text: "a "), LyricWord(t: 10.1, text: "b")]), LyricLine(t: 20, text: "")]
    #expect(WordPulse.waves(late, at: 10.2).first?.strength == 1, "a merged last word still lands the line")
}

@Test func theLightBreathesInOverALineAndOutAfter() throws {
    let words = lines[0].words
    let start = words[0].t, end = words[words.count - 1].t
    let early = WordPulse.breath(lines, at: start + 0.1)
    let late = WordPulse.breath(lines, at: end)
    #expect(early < 0.2 && late > early, "fills over the line")
    #expect(WordPulse.breath(lines, at: end + WordPulse.breathOut * 0.5) < late, "lets out after the last word")
    #expect(WordPulse.breath(lines, at: end + WordPulse.breathOut + 0.01) == 0, "and is empty a second later")
    let short = [LyricLine(t: 10, text: "oh", words: [LyricWord(t: 10, text: "oh")]), LyricLine(t: 20, text: "")]
    #expect(WordPulse.breath(short, at: 10) < 0.05, "a one-word line doesn't pump the light")
}

@Test func singingCarriesAcrossLinesButNotIntoAGap() throws {
    let song = LyricsTime.withWords([
        LyricLine(t: 10, text: "hold on to the glow"), LyricLine(t: 15, text: "don't let it go"),
        LyricLine(t: 18, text: ""), LyricLine(t: 26, text: "paper lanterns"), LyricLine(t: 30, text: "")])
    let end0 = song[0].words.last!.t
    #expect(WordPulse.singing(song, at: 12))
    #expect(WordPulse.singing(song, at: max(end0 + 1.5, 14.9)), "between two lines of a verse")
    #expect(!WordPulse.singing(song, at: 21), "an instrumental gap")
    #expect(!WordPulse.singing(song, at: 5), "before the first line")
    #expect(WordPulse.spot(song, at: 12) != WordPulse.spot(song, at: 27), "the next section starts elsewhere")
}

@Test func theEightSpotsAreTheCornersAndTheMiddlesOfTheEdges() {
    let w = 1600.0, h = 1000.0
    func point(_ n: Int) -> (Double, Double) {
        // the screen's edge, seen from the centre in the spot's direction (y grows downward)
        let a = WordPulse.around(spot: n, width: w, height: h) * 2 * .pi
        let dx = sin(a), dy = -cos(a)
        let t = min(abs(dx) > 1e-9 ? (w / 2) / abs(dx) : .infinity, abs(dy) > 1e-9 ? (h / 2) / abs(dy) : .infinity)
        return ((w / 2 + dx * t).rounded(), (h / 2 + dy * t).rounded())
    }
    let expected: [(Double, Double)] = [(800, 0), (1600, 0), (1600, 500), (1600, 1000), (800, 1000), (0, 1000), (0, 500), (0, 0)]
    for (n, e) in expected.enumerated() { #expect(point(n) == e, "spot \(n)") }
    #expect(WordPulse.around(spot: 8, width: w, height: h) == WordPulse.around(spot: 0, width: w, height: h), "and round again")
}
