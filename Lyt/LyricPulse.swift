import Foundation
import LytCore

/// For the light's Lyrics animation (see `WordPulse`), on the same clock the lyric windows use: the ripples the sung
/// words have sent round the screen's edge, how far the light has breathed in, and whether someone is singing. Asked
/// once a frame by the light.
@MainActor
final class LyricPulse {
    private let player: PlayerBridge
    private let lyrics: LyricsService

    init(player: PlayerBridge, lyrics: LyricsService) {
        self.player = player
        self.lyrics = lyrics
    }

    struct State {
        var waves: [WordPulse.Wave] = []
        var breath = 0.0
        var singing = false
        /// Which spot this section's ripples start from (see `WordPulse.spots`); nil before the first line.
        var spot: Int?
    }

    func state(at date: Date = Date()) -> State {
        guard let now = player.now, now.playing, !lyrics.lines.isEmpty else { return State() }
        let t = now.position(at: date) - lyrics.nudge + LyricsService.lead
        let lines = lyrics.lines
        return State(waves: WordPulse.waves(lines, at: t), breath: WordPulse.breath(lines, at: t),
                     singing: WordPulse.singing(lines, at: t), spot: WordPulse.spot(lines, at: t))
    }
}
