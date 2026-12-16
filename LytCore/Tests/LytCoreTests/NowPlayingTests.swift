import Foundation
import Testing
@testable import LytCore

@Test func readsASpotifyReply() throws {
    let reply = "playing\tSunflower\tPost Malone\tSpider-Man\t158.04\t12,5\thttps://i.scdn.co/image/ab67\tspotify:track:1"
    let n = try #require(NowPlaying.parse(reply, from: .spotify))
    #expect(n.title == "Sunflower" && n.artist == "Post Malone" && n.album == "Spider-Man")
    #expect(n.duration == 158.04)
    #expect(n.position == 12.5) // comma decimal from some locales
    #expect(n.playing)
    #expect(n.artworkURL?.host == "i.scdn.co")
    #expect(n.trackID == "spotify:track:1")
}

@Test func readsAMusicReplyWithoutArtworkURL() throws {
    let n = try #require(NowPlaying.parse("paused\tSafe and Sound\tCapital Cities\tIn a Tidal Wave\t192\t3\t\tABC123", from: .music))
    #expect(!n.playing)
    #expect(n.artworkURL == nil)
    #expect(n.trackID == "ABC123")
}

@Test func stoppedOrGarbageIsNothing() {
    #expect(NowPlaying.parse("stopped", from: .music) == nil)
    #expect(NowPlaying.parse("", from: .spotify) == nil)
    #expect(NowPlaying.parse("playing\tonly\tthree", from: .spotify) == nil)
}

@Test func positionMovesOnOnlyWhilePlaying() throws {
    let t0 = Date(timeIntervalSince1970: 1000)
    let playing = try #require(NowPlaying.parse("playing\ta\tb\tc\t100\t10\t\tid", from: .music, at: t0))
    #expect(playing.position(at: t0.addingTimeInterval(5)) == 15)
    #expect(playing.position(at: t0.addingTimeInterval(500)) == 100) // never past the end
    let paused = try #require(NowPlaying.parse("paused\ta\tb\tc\t100\t10\t\tid", from: .music, at: t0))
    #expect(paused.position(at: t0.addingTimeInterval(5)) == 10)
}

@Test func followsThePlayingPlayer() throws {
    let s = try #require(NowPlaying.parse("paused\ta\tb\tc\t1\t0\t\t1", from: .spotify))
    let m = try #require(NowPlaying.parse("playing\ta\tb\tc\t1\t0\t\t2", from: .music))
    #expect(NowPlaying.pick([s, m], previous: .spotify)?.player == .music)
    var m2 = m; m2.playing = false
    #expect(NowPlaying.pick([s, m2], previous: .music)?.player == .music)
}

@Test func controlScriptsTargetTheRightApp() {
    #expect(Player.spotify.controlScript(.skip(seconds: -15)) == "tell application id \"com.spotify.client\" to set player position to (player position + (-15))")
    #expect(Player.music.controlScript(.next).hasSuffix("to next track"))
}
