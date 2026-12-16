import Foundation
import Testing
@testable import LytCore

/// Plain lyrics spread over a 200 s song, as Lyt estimates them.
private func plain(_ texts: [String]) -> [LyricLine] {
    LyricsParse.spreadPlain(texts.joined(separator: "\n"), duration: 200)
}

/// Words heard for a line sung at `t`, one every 0.3 s, skipping the words in `missing`.
private func sing(_ text: String, at t: Double, missing: Set<Int> = []) -> [HeardWord] {
    text.split(separator: " ").enumerated().compactMap { i, w in missing.contains(i) ? nil : HeardWord(t: t + Double(i) * 0.3, text: String(w)) }
}

@Test func keysIgnoreSpellingAndScript() {
    #expect(LyricAlign.key("mainoo") == LyricAlign.key("mainu"))
    #expect(LyricAlign.key("mainoo") == LyricAlign.key("ਮੈਨੂੰ"))
    #expect(LyricAlign.key("Kismat") == LyricAlign.key("qismat"))
    #expect(LyricAlign.key("jaag") == LyricAlign.key("jāga"))
}

@Test func recognizedLinesBecomeAnchors() {
    let lines = plain(["meri sutti kismat jaag paee", "main hoshan sabh bhula liaan", "ik mili mainoo afsara", "kanna de vich vaaliyan"])
    // the real song sings line 1 at 31 s and line 3 at 52 s; line 0 and 2 weren't caught
    let heard = [HeardWord(t: 20, text: "uh")] + sing("main hoshan sabh bhula liaan", at: 31) + sing("kanna de vich vaaliyan", at: 52, missing: [1])
    let a = LyricAlign.anchors(lines: lines, heard: heard)
    #expect(a.keys.sorted() == [1, 3])
    #expect(abs(a[1]! - 31) < 0.01)
    #expect(abs(a[3]! - 52) < 0.01)
}

@Test func aLineCaughtFromItsThirdWordStillStartsAtTheLine() {
    let lines = plain(["jadon hone mainoo dhake aa mera paad ke"])
    let heard = sing("jadon hone mainoo dhake aa mera paad ke", at: 10, missing: [0, 1])
    let a = LyricAlign.anchors(lines: lines, heard: heard)
    #expect(abs(a[0]! - 10) < 0.05, "steps back two words from 'mainoo'")
}

@Test func aRepeatedChorusGoesToTheRightRepeat() {
    let chorus = "maine toh tere naal nachna"
    let lines = plain(["first verse line here today", chorus, "second verse line again now", chorus])
    // only the verses and the second chorus were heard
    let heard = sing("first verse line here today", at: 15) + sing("second verse line again now", at: 95) + sing(chorus, at: 140)
    let a = LyricAlign.anchors(lines: lines, heard: heard)
    #expect(a[1] == nil, "the first chorus wasn't heard, so it mustn't take the second one's time")
    #expect(abs((a[3] ?? 0) - 140) < 0.01)
}

@Test func retimeKeepsAnchorsAndOrder() {
    let lines = plain((0..<10).map { "line number \($0) with some words" })
    let r = LyricAlign.retime(lines, anchors: [2: 40, 6: 90], duration: 200)
    #expect(r[2].t == 40 && r[6].t == 90)
    #expect(zip(r, r.dropFirst()).allSatisfy { $0.t < $1.t })
    #expect(r[3].t > 40 && r[5].t < 90, "lines between are spread between the anchors")
    #expect(r[0].t >= 0)
    #expect(r[9].t <= 198, "nothing runs past the end of the song")
    #expect(r.allSatisfy { !$0.words.isEmpty }, "word timing re-estimated")
}

@Test func retimeSqueezesLinesThatWouldRunOffTheEnds() {
    let lines = plain((0..<6).map { "a line of lyrics \($0)" })
    // the first line turns out to start very early, and a middle one very late
    let r = LyricAlign.retime(lines, anchors: [1: 3, 3: 190], duration: 200)
    #expect(r[0].t >= 0 && r[0].t <= 3)
    #expect(r[5].t <= 198 && r[4].t > 190)
}

@Test func learnedTimingIsTiedToTheLyrics() throws {
    let a = plain(["one two three", "four five six"]), b = plain(["one two three", "four five seven"])
    #expect(LearnedTiming.key(for: a) != LearnedTiming.key(for: b))
    let saved = LearnedTiming(lyricsKey: LearnedTiming.key(for: a), anchors: [1: 42.5])
    let back = try JSONDecoder().decode(LearnedTiming.self, from: JSONEncoder().encode(saved))
    #expect(back == saved)
}

@Test func mergeKeepsOrderAndPriority() {
    // a new anchor that contradicts an old one wins; one that contradicts a pin loses
    let m = LyricAlign.merge(old: [1: 10, 3: 30], new: [2: 35, 4: 40], pinned: [5: 38])
    #expect(m[5] == 38)
    #expect(m[4] == nil)        // 40 for line 4 would come after line 5's 38
    #expect(m[2] == 35 && m[3] == nil) // old line 3 at 30 contradicts new line 2 at 35
    #expect(m[1] == 10)
}

@Test func pinReplacesContradictingPins() {
    let p = LyricAlign.pin(3, at: 20, to: [1: 5, 2: 25, 6: 40])
    #expect(p == [1: 5, 3: 20, 6: 40])
}

@Test func learnedTimingReadsOldFilesWithoutPins() throws {
    let old = #"{"lyricsKey":"k","anchors":{"2":10.5}}"#
    let t = try JSONDecoder().decode(LearnedTiming.self, from: Data(old.utf8))
    #expect(t.anchors == [2: 10.5] && t.pinned == nil)
}

@Test func clickLatenessLearns() {
    var c = ClickLateness()
    #expect(c.seconds == 0.5)
    for _ in 0..<12 { c.add(0.8) }
    #expect(abs(c.seconds - 0.725) < 0.001) // (0.5·4 + 0.8·12) / 16
    let counted = c.add(4)
    #expect(!counted)                      // lyrics that were off, not lateness
    for _ in 0..<200 { c.add(0.3) }
    #expect(c.seconds < 0.35 && c.count == 40)
}
