import Testing
@testable import LytCore

/// Lines two seconds apart; "" is an instrumental gap.
private func song(_ texts: [String]) -> [LyricLine] {
    texts.enumerated().map { LyricLine(t: Double($0.offset) * 2, text: $0.element) }
}

@Test func theHookSitsOnTheRightAndVersesOnTheLeft() {
    let lines = song([
        "walking down the empty road", "counting every light", "",
        "hold on to the night", "hold on to the night", "",
        "morning finds me waiting", "coffee going cold", "",
        "Hold on to the night!", "hold on, to the night",
    ])
    let p = ThreadPlan(lines: lines)
    #expect(p.side[0] == .left && p.side[1] == .left)
    #expect(p.side[3] == .right && p.side[4] == .right)
    #expect(p.side[6] == .left, "a verse after the hook goes back to the left")
    #expect(p.side[9] == .right && p.side[10] == .right, "case and punctuation don't hide a repeat")
    #expect(p.side[2] == .right && p.side[5] == .left, "a gap takes the side of what comes next")
}

@Test func twoVersesInARowAnswerEachOther() {
    let p = ThreadPlan(lines: song(["one line here", "and another", "", "a second verse", "with its own words"]))
    #expect(p.side[0] == .left && p.side[3] == .right)
    #expect(p.section[0] != p.section[3])
}

@Test func tailsOnlyAtTheEndOfARun() {
    let p = ThreadPlan(lines: song(["a b", "c d", "e f", "", "x y", "x y"]))
    #expect(p.endsRun == [false, false, true, false, false, true])
}

@Test func timestampsOpenEachBlock() {
    let p = ThreadPlan(lines: song(["a", "b", "", "c", "d"]))
    #expect(p.opensBlock == [true, false, false, true, false])
}

@Test func aLongPauseStartsANewBlockEvenWithoutAGapLine() {
    var lines = song(["first line", "second line", "third line"])
    lines.append(LyricLine(t: 40, text: "after a long break"))
    lines.append(LyricLine(t: 42, text: "and one more"))
    let p = ThreadPlan(lines: lines)
    #expect(p.opensBlock[3])
    #expect(p.endsRun[2])
    #expect(p.side[2] != p.side[3])
}

@Test func aLoneRepeatInsideAVerseDoesNotFlipSides() {
    let p = ThreadPlan(lines: song(["la la la", "something new", "more words", "la la la", "", "fresh start", "keep going"]))
    #expect(p.side[0] == p.side[1] && p.side[1] == p.side[2] && p.side[2] == p.side[3])
}

@Test func aLongVerseIsCutIntoExchanges() {
    let p = ThreadPlan(lines: song((1...12).map { "line number \($0)" }))
    #expect(p.side[0] == .left && p.side[3] == .left)
    #expect(p.side[4] == .right && p.side[8] == .left)
    #expect(p.endsRun[3] && !p.endsRun[2])
}

@Test func emptySongIsFine() {
    let p = ThreadPlan(lines: [])
    #expect(p.side.isEmpty && p.endsRun.isEmpty)
}
