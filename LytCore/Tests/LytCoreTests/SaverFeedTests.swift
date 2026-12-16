import Foundation
import Testing
@testable import LytCore

private func feed(_ pos: Double, at t: Date, playing: Bool = true) -> SaverFeed {
    SaverFeed(title: "Song", artist: "A", album: "B", duration: 200, position: pos, readAt: t, playing: playing,
              coverID: "c1", lines: [.init(t: 10, text: "one"), .init(t: 20, text: ""), .init(t: 30, text: "three")])
}

@Test func saverFeedFollowsTheSong() {
    let t0 = Date(timeIntervalSince1970: 1000)
    let f = feed(5, at: t0)
    #expect(f.line(at: t0) == nil)                          // before the first line
    #expect(f.line(at: t0 + 6) == 0)
    #expect(f.line(at: t0 + 16) == nil)                     // an instrumental gap
    #expect(f.line(at: t0 + 26) == 2)
    #expect(feed(5, at: t0, playing: false).line(at: t0 + 26) == nil)
    #expect(!f.isStale(at: t0 + 200) && f.isStale(at: t0 + 230))
}

@Test func saverFeedOnlyChangesForSomethingNew() {
    let t0 = Date(timeIntervalSince1970: 1000)
    let a = feed(5, at: t0)
    #expect(!a.differs(from: feed(15, at: t0 + 10)))        // played along
    #expect(a.differs(from: feed(60, at: t0 + 10)))         // seeked
    #expect(a.differs(from: feed(15, at: t0 + 10, playing: false)))
    let back = try! JSONDecoder().decode(SaverFeed.self, from: JSONEncoder().encode(a))
    #expect(back == a)
}
