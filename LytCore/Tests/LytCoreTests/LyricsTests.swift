import Foundation
import Testing
@testable import LytCore

// Ported from the original backlit web app's test/lrc.test.ts (MIT, see NOTICE.md), plus the lyricsfile reader.

@Test func parsesStampsSortsKeepsOneGapMarker() {
    let l = LyricsParse.lrc("[ar:x]\n[00:05.50]second\n[00:01.00]first\n[00:09.00]\n[00:10.00]\n[01:02.25]later\n")
    #expect(l.map(\.text) == ["first", "second", "", "later"])
    #expect(l[3].t == 62.25)
}

@Test func repeatedStampsAndEnhancedWordTags() {
    let l = LyricsParse.lrc("[00:10.00][00:30.00]chorus <00:10.50>word\n")
    #expect(l == [LyricLine(t: 10, text: "chorus word"), LyricLine(t: 30, text: "chorus word")])
}

@Test func offsetTagMovesLyricsEarlier() {
    #expect(LyricsParse.lrc("[offset:+500]\n[00:02.00]a\n")[0].t == 1.5)
}

@Test func lineAtFindsThePlayingLine() {
    let l = LyricsParse.lrc("[00:01.00]a\n[00:03.00]b\n[00:06.00]c\n")
    #expect(LyricsTime.lineAt(l, 0.5) == -1)
    #expect(LyricsTime.lineAt(l, 1) == 0)
    #expect(LyricsTime.lineAt(l, 5.9) == 1)
    #expect(LyricsTime.lineAt(l, 100) == 2)
}

@Test func plainLyricsSpreadAcrossTheSong() {
    let l = LyricsParse.spreadPlain("a\n\nb\nc", duration: 200)
    #expect(l.count == 3)
    #expect(l[0].t > 0 && l[2].t < 200 && l[1].t > l[0].t)
}

@Test func pickPrefersSyncedAndTheRightLength() {
    func h(_ id: Int, _ d: Double, _ synced: Bool, _ words: Bool = false) -> LyricsHit {
        LyricsHit(id: id, trackName: "Song", artistName: "Band", duration: d, hasWordSync: words, hasSyncedLyrics: synced, hasPlainLyrics: true)
    }
    #expect(LyricsLibrary.pick([h(1, 200, false), h(2, 230, true), h(3, 201, true)], title: "Song", artist: "Band", duration: 200)?.id == 3)
    #expect(LyricsLibrary.pick([h(1, 200, true), h(2, 201, true, true)], title: "Song", artist: "Band", duration: 200)?.id == 2, "word timing wins within a couple of seconds")
    #expect(LyricsLibrary.pick([h(1, 200, true), h(2, 260, true, true)], title: "Song", artist: "Band", duration: 200)?.id == 1, "but not a different edit")
    #expect(LyricsLibrary.pick([], title: "", artist: "", duration: 0) == nil)
}

@Test func titlesCompareWithoutFeaturesAndAccents() {
    #expect(LyricsLibrary.norm("Sunflower (feat. Swae Lee) [Remix]") == "sunflower")
    #expect(LyricsLibrary.norm("Beyoncé – Halo") == "beyonce halo")
    #expect(LyricsLibrary.norm("City Lights ft. Mira") == "city lights")
}

private let sampleLyricsfile = """
version: '1.0'
metadata:
  title: Heartbeat
  duration_ms: 270000
lines:
- text: I wanted you to know
  start_ms: 16340
  end_ms: 17362
  words:
  - text: 'I '
    start_ms: 16340
  - text: 'wanted '
    start_ms: 16479
  - text: know
    start_ms: 17269
- text: "Can't speak, \\"I\\" can't"
  start_ms: 28500
  end_ms: 30637
  words:
  - text: 'Can''t '
    start_ms: 28500
- text: after a break
  start_ms: 45000
  end_ms: 47000
  words: []
"""

@Test func readsLyricsfileLinesAndWords() {
    let l = LyricsParse.lyricsfile(sampleLyricsfile)
    #expect(l.map(\.text) == ["I wanted you to know", "", "Can't speak, \"I\" can't", "", "after a break"], "gap markers sit in the long breaks")
    #expect(l[0].t == 16.34 && l[0].end == 17.362)
    #expect(l[0].words.map(\.text) == ["I ", "wanted ", "know"])
    #expect(l[2].words.first?.text == "Can't ")
    #expect(LyricsTime.wordsAt(l[0], 16.4) == 1)
    #expect(LyricsTime.wordsAt(l[0], 99) == 3)
    #expect(LyricsParse.lyricsfile("") == [])
}

@Test func estimatedWordsStayInsideTheLineAndInOrder() {
    let l = LyricsTime.withWords(LyricsParse.lrc("[00:10.00]one two three four\n[00:30.00]next"))
    let a = l[0], b = l[1]
    #expect(a.words.count == 4)
    #expect(a.words[0].t == 10)
    #expect(zip(a.words, a.words.dropFirst()).allSatisfy { $0.t < $1.t })
    #expect(a.words[3].t < 12, "a short line is sung quickly, not over the whole gap")
    #expect(b.words.count == 1)
}

@Test func recordFallsBackFromWordsToLinesToPlain() {
    var r = LyricsHit(id: 1, trackName: "x", artistName: "y", duration: 200, hasWordSync: true)
    r.lyricsfile = "lines:\nnot really yaml"
    r.syncedLyrics = "[00:01.00]hello"
    #expect(LyricsLibrary.lines(from: r, duration: 200).timing == .lines)
    r.syncedLyrics = nil; r.plainLyrics = "hello\nthere"
    #expect(LyricsLibrary.lines(from: r, duration: 200).timing == .estimated)
    r.lyricsfile = sampleLyricsfile
    #expect(LyricsLibrary.lines(from: r, duration: 200).timing == .words)
}

// MARK: - what broke Hindi songs (2026-12-15)

@Test func aMissingLengthDoesNotSinkTheWholeReply() throws {
    let reply = #"""
    [{"id": 1, "trackName": "Neela Safar", "artistName": "Arun V", "albumName": "Monsoon Tapes", "duration": 277, "hasSyncedLyrics": true},
     {"id": 2, "trackName": "Neela Safar", "artistName": "Arun V", "duration": null, "hasSyncedLyrics": true},
     {"trackName": "no id, can't be fetched"},
     {"id": 3, "trackName": null, "artistName": null, "duration": 300}]
    """#
    let hits = try LyricsLibrary.decodeHits(Data(reply.utf8))
    #expect(hits.map(\.id) == [1, 2, 3])
    #expect(hits[1].duration == 0)
    #expect(LyricsLibrary.pick(hits, title: "Neela Safar", artist: "Arun V", duration: 272)?.id == 1, "the known length close to ours wins")
}

@Test func filmTagsAndScriptsCompare() {
    #expect(LyricsLibrary.norm(#"Safarnama - From "Ek Shaam""#) == "safarnama")
    #expect(LyricsLibrary.norm(#"Safarnama (From "Ek Shaam")"#) == "safarnama")
    #expect(LyricsLibrary.norm("Tu Hi Hai") != LyricsLibrary.norm("Tu Hi Tu Hai"))
    #expect(LyricsLibrary.norm("सफ़रनामा") == LyricsLibrary.norm("सफ़रनामा!"), "Devanagari titles keep their letters")
    #expect(!LyricsLibrary.norm("सफ़रनामा").isEmpty)
}

@Test func rankedPutsTheBestFirst() {
    let a = LyricsHit(id: 1, trackName: "Song", artistName: "Band", duration: 200, hasSyncedLyrics: true)
    let b = LyricsHit(id: 2, trackName: "Song", artistName: "Band", duration: 0, hasSyncedLyrics: true)
    let c = LyricsHit(id: 3, trackName: "Other", artistName: "Else", duration: 200, hasPlainLyrics: true)
    #expect(LyricsLibrary.ranked([c, b, a], title: "Song", artist: "Band", duration: 200).map(\.id) == [1, 2, 3])
}

@Test func aLoneOtherLanguageEntryLosesToTheOnesThatAgree() {
    func hit(_ id: Int, _ lyrics: String, words: Bool = false) -> LyricsHit {
        var h = LyricsHit(id: id, trackName: "Raat Chali", artistName: "Meera Das", duration: 200, hasWordSync: words, hasSyncedLyrics: true)
        h.syncedLyrics = lyrics
        return h
    }
    let hindi = "[00:13.72] रातों में दिल जगा है [00:16.00] रातों में दिल जगा है [00:20.00] चल रे मन उस ओर चल रे"
    let tamil = "[00:13.72] Malai megam pozhiyum neram nilavum mella varum"
    let hits = [hit(1, tamil, words: true), hit(2, hindi), hit(3, hindi + " ओर"), hit(4, hindi)]
    #expect(LyricsLibrary.pick(hits, title: "Raat Chali", artist: "Meera Das", duration: 200)?.id != 1)
}
