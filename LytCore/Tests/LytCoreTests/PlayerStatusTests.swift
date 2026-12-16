import Foundation
import Testing
@testable import LytCore

private let song = NowPlaying.parse("playing\tComing Up Roses\tHarry Styles\tx\t200\t5\t\tid", from: .spotify)

@Test func closedPlayerStopsTheListAtStepOne() {
    let items = PlayerStatus.checklist(for: .spotify, running: false, canRead: nil, now: nil, lyrics: .idle)
    #expect(items.map(\.mark) == [.no])
    #expect(PlayerStatus.dot(for: items) == .no)
}

@Test func refusedPermissionSaysWhereToFixIt() {
    let items = PlayerStatus.checklist(for: .music, running: true, canRead: false, now: nil, lyrics: .idle)
    #expect(items.map(\.mark) == [.ok, .no])
    #expect(items[1].detail?.contains("Automation") == true)
}

@Test func everythingTrueIsAllGreen() {
    let items = PlayerStatus.checklist(for: .spotify, running: true, canRead: true, now: song, lyrics: .found(.lines))
    #expect(items.map(\.mark) == [.ok, .ok, .ok, .ok])
    #expect(items[2].title == "Playing “Coming Up Roses”")
    #expect(items[3].title == "Lyrics found, timed line by line")
    #expect(PlayerStatus.dot(for: items) == .ok)
}

@Test func theOtherPlayerIsNotPlaying() {
    let items = PlayerStatus.checklist(for: .music, running: true, canRead: true, now: song, lyrics: .found(.words))
    #expect(items.last?.title == "Nothing playing in Music")
}

@Test func stillLookingIsWaiting() {
    let items = PlayerStatus.checklist(for: .spotify, running: true, canRead: true, now: song, lyrics: .loading)
    #expect(PlayerStatus.dot(for: items) == .waiting)
}
