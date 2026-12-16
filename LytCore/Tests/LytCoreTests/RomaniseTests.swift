import Testing
@testable import LytCore

@Suite struct RomaniseTests {
    @Test func commonWords() {
        let cases: [(String, String)] = [
            ("ज़मीन से उठा के", "zamin se utha ke"),
            ("जिंदगानी लंबी है", "jindgani lambi hai"),
            ("रूठे दोस्त को मना ले", "ruthe dost ko mana le"),
            ("आसमा नीला है", "aasma nila hai"),
            ("मैं तुमसे कहना भूल गया", "main tumse kahna bhul gaya"),
            ("क्या समझ", "kya samajh"),
            ("कमल अंबर ज्ञान", "kamal ambar gyan"),
            ("दिल", "dil"),
            ("न", "na"),
        ]
        for (dev, latin) in cases { #expect(Romanise.hindi(dev) == latin, "\(dev)") }
    }

    @Test func keepsOtherTextAndCapitalises() {
        #expect(Romanise.hindi("Oh, दिल है ना!") == "Oh, dil hai na!")
        #expect(Romanise.hindi("दिल है", capitalise: true) == "Dil hai")
        #expect(Romanise.hindi("plain English", capitalise: true) == "plain English")
        #expect(!Romanise.hasDevanagari("zamin"))
        #expect(Romanise.hasDevanagari("ज़मीन"))
    }
}

@Suite struct RomanisedPickTests {
    // made-up lines, in Devanagari and as people type them in Latin letters
    static let devanagari = "शाम की चाय\nघर की छत पर\nदिल की बातें\nनीला आसमान\nरात लंबी है"
    static let latin = "[00:32.37] Shaam ki chai, ghar ki chhat par\n[00:38.22] Dil ki baatein\n[00:44.00] Neela aasmaan\n[00:50.00] Raat lambi hai"

    static func hits() -> [LyricsHit] {
        var out: [LyricsHit] = []
        for (k, d) in [291.0, 290, 292.9, 291, 286].enumerated() {
            var h = LyricsHit(id: k + 1, trackName: "Shaam Ki Chai", artistName: "Test Artist", duration: d, hasPlainLyrics: true)
            h.plainLyrics = devanagari
            out.append(h)
        }
        var r = LyricsHit(id: 99, trackName: "SHAAM KI CHAI", artistName: "TEST ARTIST", duration: 293, hasSyncedLyrics: true)
        r.syncedLyrics = latin
        out.append(r)
        return out
    }

    @Test func prefersTheRomanisedEntry() {
        let best = LyricsLibrary.pick(Self.hits(), title: "Shaam Ki Chai", artist: "Test Artist", duration: 286, romanised: true)
        #expect(best?.id == 99)
    }

    @Test func devanagariAndRomanisedVersionsAgree() {
        #expect((LyricsLibrary.agreement(Self.hits())[99] ?? 0) >= 1)
    }

    @Test func romanisesALineAndItsWords() {
        let l = LyricLine(t: 1, text: "दिल है", words: [LyricWord(t: 1, text: "दिल "), LyricWord(t: 1.5, text: "है")])
        let r = Romanise.line(l)
        #expect(r.text == "Dil hai")
        #expect(r.words.map(\.text) == ["Dil ", "hai"])
        #expect(r.words.map(\.t) == [1, 1.5])
    }
}

@Suite struct LooseWordsTests {
    @Test func devanagariMeetsLatinSpelling() {
        #expect(Romanise.looseWords("एक नाम है") == Romanise.looseWords("Ek naam hai"))
        #expect(Romanise.looseWords("दोनों साथ") == Romanise.looseWords("Dono saath."))
        #expect(Romanise.looseWords("दोनों क़दम आगे हैं") == Romanise.looseWords("Dono qadam aage hain"))
        #expect(Romanise.looseWords("एक मैं हूँ, एक तू है") == Romanise.looseWords("Ek main hoon,ek tu hai"))
    }
}
