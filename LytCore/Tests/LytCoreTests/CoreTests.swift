import Foundation
import Testing
@testable import LytCore

let pink = RGB(1, 0.2, 0.7), blue = RGB(0.2, 0.4, 1)

@Test func stopsRunInOrderFromZeroToOne() {
    for mode in GradientMode.allCases {
        let s = GlowPalette.stops(primary: pink, secondary: blue, mode: mode)
        #expect(s.first?.location == 0)
        #expect(s.last?.location == 1)
        #expect(zip(s, s.dropFirst()).allSatisfy { $0.location <= $1.location })
    }
}

@Test func loopHasNoSeam() {
    let s = GlowPalette.stops(primary: pink, secondary: blue, mode: .two)
    #expect(s.first?.color == s.last?.color)
}

@Test func primaryGetsItsShareOfTheTurn() {
    let s = GlowPalette.stops(primary: pink, secondary: blue, mode: .two, primaryShare: 0.6)
    // solid stretches come in pairs of stops with the same colour
    var p = 0.0, q = 0.0
    for (a, b) in zip(s.dropFirst(), s.dropFirst(2)) where a.color == b.color {
        if a.color == pink { p += b.location - a.location } else if a.color == blue { q += b.location - a.location }
    }
    #expect(abs(p / q - 1.5) < 0.0001)
}

@Test func oneColourModeNeverShowsTheSecondary() {
    let s = GlowPalette.stops(primary: pink, secondary: blue, mode: .one)
    #expect(!s.contains { $0.color == blue })
}

@Test func hsbToRgb() {
    #expect(HSB(h: 0, s: 1, b: 1).rgb == RGB(1, 0, 0))
    #expect(HSB(h: 1.0 / 3, s: 1, b: 1).rgb == RGB(0, 1, 0))
    #expect(HSB(h: 0.5, s: 0, b: 0.5).rgb == RGB(0.5, 0.5, 0.5))
}

@Test func oldSettingsStillLoad() throws {
    let old = #"{"thickness": 99, "gradient": "one", "somethingRemoved": true}"#
    let p = try JSONDecoder().decode(Prefs.self, from: Data(old.utf8))
    #expect(p.gradient == .one)
    #expect(p.thickness == 40) // clamped
    #expect(p.motion == .musicSync) // missing → default
    #expect(p.lightOn)
}

@Test func prefsRoundTrip() throws {
    var p = Prefs(); p.display = "12345"; p.primary = HSB(h: 0.1, s: 0.2, b: 0.3)
    #expect(try JSONDecoder().decode(Prefs.self, from: JSONEncoder().encode(p)) == p)
}
