import Testing
@testable import LytCore

/// `n` pixels of each colour, as RGBA bytes.
private func px(_ cols: [(UInt8, UInt8, UInt8)], n: Int = 50) -> [UInt8] {
    cols.flatMap { c in (0..<n).flatMap { _ in [c.0, c.1, c.2, 255] } }
}

@Test func findsTheVividColoursInMostlyDarkArt() {
    let p = ArtPalette.colors(rgba: px([(10, 8, 12), (10, 8, 12), (10, 8, 12), (220, 30, 140), (120, 40, 230)]))
    #expect(p.count >= 2)
    #expect(p.contains { $0.r > 200 / 255 }, "expected a magenta-ish colour in \(p)")
}

@Test func greysBecomeWarmWhiteColoursStayBright() {
    let w = ArtPalette.toLight((128, 128, 128))
    #expect(w.r > 190 && w.g > 190)
    let m = ArtPalette.toLight((90, 10, 60))
    #expect(max(m.r, m.g, m.b) > 200)
}

@Test func emptyInputStillReturnsAColour() {
    #expect(ArtPalette.colors(rgba: []).count == 1)
}

@Test func sameArtGivesTheSameGlow() {
    let art = px([(200, 60, 20), (20, 90, 200), (240, 240, 240)], n: 30)
    #expect(ArtPalette.colors(rgba: art) == ArtPalette.colors(rgba: art))
}

@Test func pairFillsInASecondColour() {
    let one = ArtPalette.pair([RGB(1, 0, 0)])
    #expect(one.primary == RGB(1, 0, 0))
    #expect(one.secondary != one.primary)
}
