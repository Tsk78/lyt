import Foundation
import Testing
@testable import LytCore

@Test func tonearmFollowsProgressAndSnaps() {
    let arm = Tonearm(lead: 18, inner: 38, grace: 3)
    #expect(arm.angle(progress: 0) == 18)
    #expect(arm.angle(progress: 0.5) == 28)
    #expect(arm.angle(progress: 2) == 38)
    #expect(arm.spot(angle: 5) == .rest)
    #expect(arm.spot(angle: 16) == .record(0))          // just short of the edge still lands on it
    #expect(arm.spot(angle: 28) == .record(0.5))
    #expect(arm.spot(angle: 50) == .record(1))
    #expect(arm.limit(-20) == -4)
    #expect(arm.limit(60) == 42)
}

@Test func crateKeepsNewestFirstWithoutRepeats() {
    var c = Crate()
    func r(_ i: Int) -> Crate.Record { .init(player: "spotify", trackID: "t\(i)", title: "\(i)", artist: "a", album: "b") }
    for i in 0..<Crate.limit { c.add(r(i)) }
    #expect(c.records.first?.trackID == "t\(Crate.limit - 1)")
    c.add(r(3))
    #expect(c.records.first?.trackID == "t3")
    #expect(c.records.count == Crate.limit)
    let dropped = c.add(r(99))
    #expect(dropped.map(\.trackID) == ["t0"])
}

@Test func turntablePrefsReadOldSettings() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"lightOn":false}"#.utf8))
    #expect(p.turntable == TurntablePrefs())
    let t = try JSONDecoder().decode(TurntablePrefs.self, from: Data(#"{"crackleVolume":7,"side":"clock"}"#.utf8))
    #expect(t.crackleVolume == 1 && t.side == .clock && t.needleSound)
}

@Test func playTrackScriptsAreSafe() {
    #expect(Player.spotify.controlScript(.playTrack("spotify:track:abc\"; do shell script \"x")) ==
            #"tell application id "com.spotify.client" to play track "spotify:track:abcdoshellscriptx""#)
    #expect(Player.music.controlScript(.seek(12.5)).hasSuffix("set player position to 12.50"))
}

@Test func lockScreenPrefsReadOldSettings() throws {
    let p = try JSONDecoder().decode(Prefs.self, from: Data(#"{"lightOn":false}"#.utf8))
    #expect(!p.lockScreen.on && p.lockScreen.lyrics)
    let l = try JSONDecoder().decode(LockScreenPrefs.self, from: Data(#"{"on":true,"lyrics":"yes"}"#.utf8))
    #expect(l.on && l.lyrics)
    #expect(p.lockScreen.finish == .white && l.finish == .white)
}

@Test func lockScreenFinishDecodesTolerantly() throws {
    let g = try JSONDecoder().decode(LockScreenPrefs.self, from: Data(#"{"on":true,"finish":"graphite"}"#.utf8))
    #expect(g.on && g.finish == .graphite)
    let bad = try JSONDecoder().decode(LockScreenPrefs.self, from: Data(#"{"on":true,"lyrics":false,"finish":"gold"}"#.utf8))
    #expect(bad.on && !bad.lyrics && bad.finish == .white)
    var round = LockScreenPrefs(); round.finish = .graphite
    #expect(try JSONDecoder().decode(LockScreenPrefs.self, from: JSONEncoder().encode(round)) == round)
}
