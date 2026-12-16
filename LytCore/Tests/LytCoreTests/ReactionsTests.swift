import Foundation
import Testing
@testable import LytCore

/// Lines `gap` seconds apart, words timed through `withWords`; "" is an instrumental gap.
private func song(_ texts: [String], gap: Double = 10) -> [LyricLine] {
    LyricsTime.withWords(texts.enumerated().map { LyricLine(t: Double($0.offset) * gap, text: $0.element) })
}

private func kinds(_ text: String) -> [ReactionKind] {
    ReactionPlan.matches(in: song([text])[0].words).map(\.kind)
}

@Test func breakYourHeartBreaksTheHeartOnTheWordHeart() throws {
    let lines = song(["Baby please don't break your heart tonight"])
    let r = try #require(ReactionPlan(lines: lines).at(line: 0).first)
    #expect(r.kind == .heartbreak)
    #expect(lines[0].words[r.word].text.trimmingCharacters(in: .whitespaces) == "heart", "lands on the last word of the phrase")
    #expect(r.t == lines[0].words[r.word].t)
    #expect(r.kind.emoji == "💔")
}

@Test func eachPhraseFindsItsReaction() {
    #expect(kinds("my heart is yours") == [.heartbeat])
    #expect(kinds("I love you more") == [.hearts])
    #expect(kinds("don't you cry") == [.tear])
    #expect(kinds("we're on fire") == [.flame])
    #expect(kinds("dancing in the rain") == [.bounce, .rain])
    #expect(kinds("under the stars") == [.sparkle])
    #expect(kinds("one more kiss") == [.kiss])
    #expect(kinds("call me maybe") == [.phone])
    #expect(kinds("a broken record") == [.heartbreak])
    #expect(kinds("Heartbreaker!") == [.heartbreak])
}

@Test func onlyWholeWordsCount() {
    #expect(kinds("heartless and cold").isEmpty, "heartless is not heart")
    #expect(kinds("a firewall of words").isEmpty)
    #expect(kinds("the brainstorm").isEmpty)
    #expect(kinds("starling skyline").isEmpty)
    #expect(kinds("dilemma").isEmpty, "dil inside a longer word")
    #expect(kinds("HEART, heart.") == [.heartbeat, .heartbeat], "case and punctuation don't matter")
}

@Test func hindiAndPunjabiSpellingsCount() {
    #expect(kinds("tera mera dil") == [.heartbeat])
    #expect(kinds("dil toota hai") == [.heartbreak])
    #expect(kinds("tujhse pyaar hua") == [.hearts])
    #expect(kinds("ishq mein") == [.hearts])
    #expect(kinds("aansu behte") == [.tear])
    #expect(kinds("aag lagi") == [.flame])
    #expect(kinds("baarish mein") == [.rain])
    #expect(kinds("sitaare chamke") == [.sparkle])
    #expect(kinds("nach le") == [.bounce])
    #expect(kinds("मेरा दिल") == [.heartbeat], "Devanagari")
    #expect(kinds("ਤੇਰਾ ਦਿਲ") == [.heartbeat], "Gurmukhi")
    #expect(kinds("बारिश में") == [.rain])
}

@Test func everyMatchOnALineCountsInWordOrder() {
    let lines = song(["I love you, don't break my heart under the stars"])
    let rs = ReactionPlan(lines: lines).at(line: 0)
    #expect(rs.map(\.kind) == [.hearts, .heartbreak, .sparkle])
    #expect(rs.map(\.word) == rs.map(\.word).sorted())
    let words = rs.map { lines[0].words[$0.word].text.trimmingCharacters(in: .whitespaces.union(.punctuationCharacters)) }
    #expect(words == ["you", "heart", "stars"])
}

@Test func nothingIsThinnedOut() {
    // lines 1 s apart, every one with a heart, and a chorus that comes back
    let plan = ReactionPlan(lines: song(Array(repeating: "my heart", count: 6), gap: 1))
    #expect(plan.reactions.count == 6)
    #expect(plan.reactions.allSatisfy { $0.kind == .heartbeat })
}

@Test func gapsNeverReactAndLinesWithoutWordTimingStillDo() throws {
    let lines = [LyricLine(t: 0, text: ""), LyricLine(t: 10, text: "no more tears")]
    let plan = ReactionPlan(lines: lines)
    #expect(plan.at(line: 0).isEmpty)
    let r = try #require(plan.at(line: 1).first)
    #expect(r.kind == .tear && r.word == 0 && r.t == 10, "the whole line counts as one word")
    #expect(ReactionPlan(lines: song(["", "", ""])).reactions.isEmpty)
}

@Test func forcingPutsAKindAfterTheLastWordOfEveryLine() {
    let lines = song(["one", "two words", "", "three"])
    let plan = ReactionPlan(lines: lines, forcing: .kiss)
    #expect(plan.reactions.map(\.line) == [0, 1, 3])
    #expect(plan.at(line: 1).first?.word == 1)
    #expect(plan.reactions.allSatisfy { $0.kind == .kiss })
}
