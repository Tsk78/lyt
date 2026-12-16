import Foundation
import Testing
@testable import LytCore

private let t0 = Date(timeIntervalSinceReferenceDate: 1000)

private func read(_ position: Double, playing: Bool = true, after: Double = 0, track: String = "a", player: Player = .spotify) -> NowPlaying {
    NowPlaying(player: player, title: "Song", artist: "Artist", album: "Album", duration: 200, position: position,
               playing: playing, artworkURL: nil, trackID: track, readAt: t0.addingTimeInterval(after))
}

@Test func playingOnAsPredictedIsNotASeek() {
    #expect(SeekDetector.judge(previous: read(30), read: read(30.5, after: 0.5)) == .steady)
    #expect(SeekDetector.judge(previous: read(30), read: read(32.1, after: 2)) == .steady)
}

@Test func aSmallSlipIsDriftNotASeek() {
    #expect(SeekDetector.judge(previous: read(30), read: read(30.9, after: 0.5)) == .drift)
    #expect(SeekDetector.judge(previous: read(30), read: read(30.0, after: 0.5)) == .drift)
}

@Test func aJumpWhilePlayingIsASeek() {
    #expect(SeekDetector.judge(previous: read(30), read: read(80, after: 0.5)) == .seek(from: 30.5, to: 80))
    #expect(SeekDetector.judge(previous: read(30), read: read(10, after: 0.5)) == .seek(from: 30.5, to: 10))
    // a short skip back still counts
    #expect(SeekDetector.judge(previous: read(30), read: read(29.5, after: 0.5)) == .seek(from: 30.5, to: 29.5))
}

@Test func whilePausedThePositionShouldStayPut() {
    #expect(SeekDetector.judge(previous: read(30, playing: false), read: read(30, playing: false, after: 5)) == .steady)
    #expect(SeekDetector.judge(previous: read(30, playing: false), read: read(60, playing: false, after: 0.5)) == .seek(from: 30, to: 60))
}

@Test func pausingOrResumingBetweenReadsIsNotASeek() {
    // paused somewhere in the last 2 s: anywhere from 30 to 32 is fine
    #expect(SeekDetector.judge(previous: read(30), read: read(31.2, playing: false, after: 2)) == .steady)
    // resumed somewhere in the last 2 s
    #expect(SeekDetector.judge(previous: read(30, playing: false), read: read(30.4, after: 2)) == .steady)
    // but a jump while pausing is still a seek
    #expect(SeekDetector.judge(previous: read(30), read: read(90, playing: false, after: 2)) == .seek(from: 32, to: 90))
}

@Test func aNewSongIsNotASeek() {
    #expect(SeekDetector.judge(previous: read(150), read: read(0.5, after: 0.5, track: "b")) == .newSong)
    #expect(SeekDetector.judge(previous: read(150), read: read(0.5, after: 0.5, player: .music)) == .newSong)
    #expect(SeekDetector.judge(previous: nil, read: read(42)) == .newSong)
}

@Test func theEndOfTheSongDoesNotLookLikeASeek() {
    // the player stops counting at the song's length
    #expect(SeekDetector.judge(previous: read(199.5), read: read(200, after: 2)) == .steady)
}
