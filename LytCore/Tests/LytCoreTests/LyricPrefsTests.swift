import Foundation
import Testing
@testable import LytCore

@Test func oldSettingsWithoutLyricsStillLoad() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"thickness": 20}"#.utf8))
    #expect(p.thickness == 20)
    #expect(p.lyrics == LyricPrefs())
}

@Test func lyricSettingsSurviveARoundTripAndClamp() throws {
    var p = Prefs()
    p.lyrics.size = 1.4; p.lyrics.font = .futura
    let back = try JSONDecoder().decode(Prefs.self, from: JSONEncoder().encode(p))
    #expect(back.lyrics.size == 1.4 && back.lyrics.font == .futura)
    let wild = try JSONDecoder().decode(LyricPrefs.self, from: Data(#"{"size": 9, "dim": -1, "font": "comic"}"#.utf8))
    #expect(wild.size == 2 && wild.dim == 0 && wild.font == .system)
}

@Test func styleSwitcherWrapsAround() {
    let s = LyricStyle.allCases.first!
    #expect(s.step(LyricStyle.allCases.count) == s)
    #expect(s.step(-1) == LyricStyle.allCases.last!)
}

@Test func contrastMatchesTheWcagFigures() {
    #expect(abs(Contrast.ratio(RGB(1, 1, 1), RGB(0, 0, 0)) - 21) < 0.01)
    #expect(abs(Contrast.ratio(RGB(0.5, 0.5, 0.5), RGB(0.5, 0.5, 0.5)) - 1) < 0.01)
}

@Test func coverColoursStayReadable() {
    // a dark navy cover with a dark red: both too dark to read as they are
    for (a, b) in [(RGB(0.05, 0.08, 0.25), RGB(0.4, 0.02, 0.05)), (RGB(0.9, 0.85, 0.2), RGB(1, 1, 1)), (RGB(0, 0, 0), RGB(0, 0, 0))] {
        for dim in [0.0, 0.45, 0.9] {
            let c = LyricColors.fromCover(a, b, dim: dim)
            #expect(c.dim >= dim, "never lighter than asked")
            let behind = Contrast.behind(a, dim: c.dim)
            #expect(Contrast.ratio(c.highlight, behind) >= 4.5, "highlight on \(a) dim \(dim)")
            #expect(Contrast.ratio(c.text, behind) >= 4.5, "text on \(a) dim \(dim)")
        }
    }
}

@Test func customColoursAreUsedWhenNotMatchingTheCover() {
    var l = LyricPrefs()
    l.matchAlbum = false
    #expect(l.colors(album: (RGB(1, 0, 0), RGB(0, 1, 0))).text == l.text.rgb)
    l.matchAlbum = true
    #expect(l.colors(album: nil).highlight == l.highlight.rgb, "no cover yet: the chosen colours")
}

@Test func reactionsAreOnByDefaultAndDecodeTolerantly() throws {
    #expect(LyricPrefs().reactions)
    let old = try JSONDecoder().decode(LyricPrefs.self, from: Data(#"{"size": 1.2}"#.utf8))
    #expect(old.reactions, "settings saved before reactions existed turn them on")
    let junk = try JSONDecoder().decode(LyricPrefs.self, from: Data(#"{"reactions": "maybe"}"#.utf8))
    #expect(junk.reactions)
    var p = LyricPrefs(); p.reactions = false
    #expect(try JSONDecoder().decode(LyricPrefs.self, from: JSONEncoder().encode(p)).reactions == false)
}
