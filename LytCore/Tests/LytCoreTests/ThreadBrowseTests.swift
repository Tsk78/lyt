import Testing
@testable import LytCore

private let song = [
    LyricLine(t: 10, text: "first line"),
    LyricLine(t: 14, text: ""),
    LyricLine(t: 20, text: "second line"),
]

@Test func startsLiveAndScrollingDownDoesNothing() {
    var b = ThreadBrowse()
    #expect(!b.browsing)
    let r1 = b.scrolled(.down, atEnd: false, at: 1)
    #expect(!r1)
    let r2 = b.scrolled(.down, atEnd: true, at: 1)
    #expect(!r2)
    #expect(!b.browsing)
}

@Test func scrollingUpStartsBrowsing() {
    var b = ThreadBrowse()
    let r3 = b.scrolled(.up, atEnd: false, at: 5)
    #expect(r3)
    #expect(b.browsing)
    // more scrolling keeps browsing, in either direction, away from the end
    let r4 = b.scrolled(.up, atEnd: false, at: 6)
    #expect(!r4)
    let r5 = b.scrolled(.down, atEnd: false, at: 7)
    #expect(!r5)
    #expect(b.browsing)
}

@Test func scrollingDownIntoTheEndGoesBackToLive() {
    var b = ThreadBrowse()
    b.scrolled(.up, atEnd: false, at: 0)
    // scrolling up while already at the end (the last line is on screen) stays browsing
    let r6 = b.scrolled(.up, atEnd: true, at: 1)
    #expect(!r6)
    let r7 = b.scrolled(.down, atEnd: true, at: 2)
    #expect(r7)
    #expect(!b.browsing)
}

@Test func tenQuietSecondsGoBackToLive() {
    var b = ThreadBrowse()
    b.scrolled(.up, atEnd: false, at: 100)
    let r8 = b.tick(at: 105)
    #expect(!r8)
    b.scrolled(.up, atEnd: false, at: 108)   // touching it again restarts the wait
    let r9 = b.tick(at: 117.9)
    #expect(!r9)
    let r10 = b.tick(at: 118)
    #expect(r10)
    #expect(!b.browsing)
    let r11 = b.tick(at: 200)
    #expect(!r11)                 // nothing to do when live
}

@Test func pointingAtALineKeepsBrowsing() {
    var b = ThreadBrowse()
    b.touched(at: 50)                         // live: nothing to keep
    b.scrolled(.up, atEnd: false, at: 0)
    b.touched(at: 9)
    let early = b.tick(at: 15)
    #expect(!early)
    let late = b.tick(at: 19)
    #expect(late)
}

@Test func backToLiveButton() {
    var b = ThreadBrowse()
    b.scrolled(.up, atEnd: false, at: 0)
    b.backToLive()
    #expect(!b.browsing)
}

@Test func liveClicksPinAndBrowsingClicksSeek() {
    var b = ThreadBrowse()
    #expect(b.click(line: 0, lines: song, nudge: 0, lead: 0.12) == .pin(0))
    b.scrolled(.up, atEnd: false, at: 0)
    guard case .seek(let t) = b.click(line: 2, lines: song, nudge: 1.5, lead: 0.12) else {
        Issue.record("expected a seek"); return
    }
    #expect(abs(t - (20 + 1.5 - 0.12 - 0.4)) < 1e-9)
}

@Test func wordlessLinesAndBadIndexesDoNothing() {
    var b = ThreadBrowse()
    #expect(b.click(line: 1, lines: song, nudge: 0, lead: 0.12) == .nothing)
    #expect(b.click(line: 9, lines: song, nudge: 0, lead: 0.12) == .nothing)
    b.scrolled(.up, atEnd: false, at: 0)
    #expect(b.click(line: 1, lines: song, nudge: 0, lead: 0.12) == .nothing)
    #expect(b.click(line: -1, lines: song, nudge: 0, lead: 0.12) == .nothing)
}

@Test func seekTargetNeverGoesBeforeTheStart() {
    #expect(ThreadBrowse.seekTarget(lineTime: 0.2, nudge: 0, lead: 0.12) == 0)
    #expect(ThreadBrowse.seekTarget(lineTime: 3, nudge: -5, lead: 0.12) == 0)
    // the inverse of position → lyric time (position − nudge + lead), then 0.4 s early
    let pos = ThreadBrowse.seekTarget(lineTime: 42, nudge: 0.8, lead: 0.12)
    #expect(abs((pos - 0.8 + 0.12) - (42 - 0.4)) < 1e-9)
}
