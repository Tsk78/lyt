import Foundation

/// Tells a jump in the song (someone seeking in Spotify or Music) from the position simply moving on between reads.
///
/// Players don't announce seeks, so each read is compared with where the last read says the song should be by now.
public enum SeekDetector {
    /// Further than this from where the song should be: a seek.
    public static let threshold = 0.75
    /// Within this: the position is as predicted, and the last read is still good to predict from.
    public static let slack = 0.25

    public enum Verdict: Equatable, Sendable {
        /// Another song or player (or the first read): not a seek.
        case newSong
        /// Where it should be.
        case steady
        /// A little off (clocks drift, the player buffered): worth taking the new read, but not a seek.
        case drift
        /// The song jumped: it was at `from` (as far as we knew) and is now at `to`.
        case seek(from: Double, to: Double)
    }

    public static func judge(previous: NowPlaying?, read: NowPlaying) -> Verdict {
        guard let p = previous, p.player == read.player, p.trackID == read.trackID else { return .newSong }
        let elapsed = max(0, read.readAt.timeIntervalSince(p.readAt))
        // where it could be now: if it played or paused in between, anywhere from where it was to where it'd have got to
        let lo: Double, hi: Double
        switch (p.playing, read.playing) {
        case (true, true): lo = p.position + elapsed; hi = lo
        case (false, false): lo = p.position; hi = lo
        default: lo = p.position; hi = p.position + elapsed
        }
        let cap = p.duration > 0 ? p.duration : .infinity
        let (a, b) = (min(lo, cap), min(hi, cap))
        let off = read.position < a ? a - read.position : read.position > b ? read.position - b : 0
        if off > threshold { return .seek(from: min(max(read.position, a), b), to: read.position) }
        return off > slack ? .drift : .steady
    }
}
