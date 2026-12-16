import LytCore
import Foundation
import Observation
import os

/// Finds the lyrics for whatever's playing (LRCLIB, lrclib.net) and says which line and word is being sung.
///
/// Only the song's title, artist and length go to LRCLIB. Lyrics are kept in memory for this session; timing
/// learned from the audio is saved on this Mac (`LearnedTimingStore`).
@MainActor
@Observable
final class LyricsService {
    typealias State = PlayerStatus.LyricsState

    private(set) var state: State = .idle
    private(set) var lines: [LyricLine] = []
    /// Seconds to shift the lyrics by, for this song only (positive = later). Resets with the next song.
    var nudge: Double = 0

    /// Show a line a hair early: a line takes a moment to land on screen.
    static let lead = 0.12
    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "lyrics")

    /// Which song the lyrics are for: artist, title and length. Learned timing is saved under it.
    private(set) var songKey: String?
    /// The song's length, for spreading lines.
    private(set) var duration: Double = 0
    /// Plain lyrics spread evenly: where learned timing starts from.
    private var baseLines: [LyricLine] = []
    /// Line index → start, learned from the audio (this play and earlier ones).
    private(set) var learned: [Int: Double] = [:]
    /// Lines the listener marked by clicking them as they were sung: line index → start.
    private var pins: [Int: Double] = [:]
    /// Testing (LYT_DEBUG_PLAIN): the real timing, to measure learned timing against.
    private var truth: [LyricLine]?

    private var cache: [String: LyricsLookup.Found] = [:]
    private var task: Task<Void, Never>?
    private let store = LearnedTimingStore()
    private let plainOnly = ProcessInfo.processInfo.environment["LYT_DEBUG_PLAIN"] != nil

    /// What `TimingLearner` is doing, in a few words ("Listening…", "Getting the speech model…"); nil when idle.
    var learningNote: String?
    /// What following Spotify's lyrics is doing ("timed 12 lines from Spotify's lyrics"); nil when it isn't.
    var spotifyNote: String?

    /// One line under the lyrics about their timing, when it isn't from LRCLIB.
    var timingNote: String? {
        switch state {
        case .found(.estimated):
            if let spotifyNote { return "Timing estimated · \(spotifyNote)" }
            return learningNote.map { "Timing estimated · \($0)" }
                ?? "Timing estimated: this song only has plain lyrics."
        case .found(.learned):
            let placed = "Timing learned from the audio: \(learned.count) of \(lines.filter { !$0.text.isEmpty }.count) lines placed"
            return (spotifyNote ?? learningNote).map { "\(placed) · \($0)" } ?? placed
        default:
            return nil
        }
    }

    /// The lines as first spread out, which learning re-times.
    var baseLinesForLearning: [LyricLine] { baseLines }

    /// Lyrics whose timing can be learned from the audio: plain ones, or ones already partly learned.
    var canLearn: Bool { state == .found(.estimated) || state == .found(.learned) }

    /// Call whenever what's playing may have changed.
    func follow(_ now: NowPlaying?, romanise: Bool = true) {
        guard let now else {
            songKey = nil; task?.cancel(); lines = []; baseLines = []; learned = [:]; pins = [:]; state = .idle; nudge = 0
            return
        }
        let key = "\(LyricsLibrary.norm(now.artist))|\(LyricsLibrary.norm(now.title))|\(Int(now.duration.rounded()))"
        guard key != songKey || romanise != romanised else { return }
        songKey = key
        romanised = romanise
        let cacheKey = key + (romanise ? "|latin" : "")
        duration = now.duration
        nudge = 0
        if DemoSong.on {
            task?.cancel()
            apply(LyricsLookup.Found(lines: DemoSong.lines(), timing: .words, source: "demo"))
            return
        }
        task?.cancel()
        if let hit = cache[cacheKey] {
            apply(hit)
            return
        }
        lines = []; baseLines = []; learned = [:]; pins = [:]
        state = .loading
        let plainOnly = plainOnly
        task = Task { [weak self] in
            let result = await LyricsLookup.find(title: now.title, artist: now.artist, duration: now.duration, plainOnly: plainOnly,
                                                 romanised: romanise)
            guard let self, !Task.isCancelled, self.songKey == key else { return }
            switch result {
            case .success(let found):
                self.cache[cacheKey] = found
                self.apply(found)
                Self.log.notice("lyrics for \(now.title, privacy: .public): \(found.timing.rawValue, privacy: .public), \(found.lines.count) lines, from \(found.source, privacy: .public)")
            case .failure(let f):
                self.state = .failed(f.message)
                Self.log.error("lyrics lookup failed for \(now.title, privacy: .public): \(f.message, privacy: .public)")
            }
        }
    }

    /// Whether the lyrics showing were looked up for Hindi in Latin letters.
    private var romanised = true

    private func apply(_ found: LyricsLookup.Found) {
        baseLines = found.lines
        lines = found.lines
        truth = found.truth
        learned = [:]
        pins = [:]
        marks = []
        state = found.timing == .none ? .none : .found(found.timing)
        // timing learned on an earlier play of these same lyrics
        if found.timing == .estimated, let songKey, let saved = store[songKey], saved.lyricsKey == LearnedTiming.key(for: baseLines) {
            pins = (saved.pinned ?? []).reduce(into: [:]) { $0[$1] = saved.anchors[$1] }
            learn(saved.anchors, save: false)
            Self.log.notice("using timing learned earlier: \(saved.anchors.count) of \(self.baseLines.count) lines")
        }
    }

    /// New anchors from the audio: merged with what's known (newest wins, kept in order), the lines re-timed,
    /// and saved for the next play.
    func learn(_ anchors: [Int: Double], save: Bool = true) {
        guard canLearn, !anchors.isEmpty else { return }
        relearn(LyricAlign.merge(old: learned, new: anchors, pinned: pins), save: save)
    }

    /// The listener clicked `line` as it was sung, at player position `position`. People click a little after a
    /// line starts (they hear it, then click), so the click counts as that much earlier (`ClickLateness`).
    ///
    /// Plain lyrics: the line is pinned there and the rest re-timed around it (speech recognition can't move it).
    /// Lyrics with real timing: a click close to the line's start teaches how late this listener clicks; one
    /// further off means the lyrics are off, and the whole song shifts so that line lands there (the nudge).
    func heardNow(line: Int, at position: Double) {
        guard lines.indices.contains(line), !lines[line].text.isEmpty else { return }
        marks.append(Mark(line: line, at: Date(), pins: pins, learned: learned, nudge: nudge, lateness: store.lateness, state: state))
        if marks.count > 50 { marks.removeFirst() }
        let reaction = store.lateness.seconds
        let t = max(0, position - nudge - reaction)
        if canLearn {
            pins = LyricAlign.pin(line, at: t, to: pins)
            relearn(LyricAlign.merge(old: learned, new: [:], pinned: pins), save: true)
            Self.log.notice("line \(line) marked at \(t, format: .fixed(precision: 1)) s")
        } else if case .found = state {
            let late = position - nudge - lines[line].t
            if store.lateness.add(late) {
                Self.log.notice("line \(line) clicked \(late, format: .fixed(precision: 2)) s after it started; clicks now count as \(self.store.lateness.seconds, format: .fixed(precision: 2)) s late")
            } else {
                nudge = position - reaction - lines[line].t
                Self.log.notice("line \(line) marked: lyrics shifted \(self.nudge, format: .fixed(precision: 1)) s")
            }
        }
    }

    /// Spotify's lyrics view highlighted `line` at player position `position`: pinned there, like a click, but with
    /// no allowance for reaction time and nothing to undo.
    func fromSpotify(line: Int, at position: Double) {
        guard canLearn, lines.indices.contains(line), !lines[line].text.isEmpty else { return }
        pins = LyricAlign.pin(line, at: max(0, position - nudge), to: pins)
        relearn(LyricAlign.merge(old: learned, new: [:], pinned: pins), save: true)
    }

    /// Tap-along (↓): the next line starts now. That's the line after the last one marked, if that was recent;
    /// otherwise the line whose start is nearest now.
    func tapNext(at position: Double) {
        let sung = lines.indices.filter { !lines[$0].text.isEmpty }
        guard !sung.isEmpty else { return }
        let line: Int
        if let last = marks.last, last.at > tapRunFrom, Date().timeIntervalSince(last.at) < Self.tapRun {
            guard let next = sung.first(where: { $0 > last.line }) else { return }
            line = next
        } else {
            let t = position - nudge - store.lateness.seconds
            line = sung.min { abs(lines[$0].t - t) < abs(lines[$1].t - t) }!
        }
        heardNow(line: line, at: position)
    }

    /// Undo the last click or tap (↑): timing, shift and click delay go back to how they were before it.
    func undoMark() {
        guard let m = marks.popLast() else { return }
        store.lateness = m.lateness
        nudge = m.nudge
        pins = m.pins
        if m.state == .found(.learned) || !m.learned.isEmpty {
            learned = [:]
            relearn(m.learned, save: true)
        } else if canLearn {
            // back to before anything was learned
            learned = [:]; lines = baseLines; state = m.state
            if let songKey { store[songKey] = nil }
        }
        Self.log.notice("undid the mark on line \(m.line)")
    }

    /// The song jumped. Clicks and taps made since `unsureSince` may have used the position from before the jump, so
    /// they're taken back; and the next tap starts afresh rather than continuing from a line before the jump.
    func jumped(unsureSince: Date) {
        tapRunFrom = Date()
        var dropped = 0
        while let m = marks.last, m.at >= unsureSince { undoMark(); dropped += 1 }
        if dropped > 0 { Self.log.notice("song jumped: dropped \(dropped) mark(s) made around the jump") }
    }
    private var tapRunFrom = Date.distantPast

    /// Taps this close together continue from the last one; after a longer pause the next tap starts afresh.
    static let tapRun = 20.0

    /// Clicks and taps this song, newest last, with what they changed, for undo.
    private struct Mark {
        let line: Int, at: Date
        let pins: [Int: Double], learned: [Int: Double], nudge: Double, lateness: ClickLateness, state: State
    }
    private var marks: [Mark] = []

    private func relearn(_ kept: [Int: Double], save: Bool) {
        guard kept != learned || state != .found(.learned) else { return }
        learned = kept
        lines = LyricAlign.retime(baseLines, anchors: kept, duration: duration)
        state = .found(.learned)
        if save, let songKey {
            let marked = pins.keys.filter { kept[$0] != nil }.sorted()
            store[songKey] = LearnedTiming(lyricsKey: LearnedTiming.key(for: baseLines), anchors: kept, pinned: marked.isEmpty ? nil : marked)
        }
        if let truth, truth.count == lines.count {
            // only the part of the song heard so far: later lines are still spread out
            let upTo = kept.values.max() ?? 0
            let heardPart = lines.indices.filter { !truth[$0].text.isEmpty && truth[$0].t <= upTo + 3 }
            func median(_ x: [Double]) -> Double { let s = x.sorted(); return s.isEmpty ? 0 : s[s.count / 2] }
            let learnedErr = median(heardPart.map { abs(lines[$0].t - truth[$0].t) })
            let estimateErr = median(heardPart.map { abs(baseLines[$0].t - truth[$0].t) })
            let detail = kept.sorted { $0.key < $1.key }.map { String(format: "%d:%+.1f", $0.key, $0.value - truth[$0.key].t) }.joined(separator: " ")
            Self.log.notice("learned \(kept.count) of \(self.lines.count) lines; heard part (\(heardPart.count) lines): estimate off by \(estimateErr, format: .fixed(precision: 1)) s, learned \(learnedErr, format: .fixed(precision: 1)) s (medians); anchors \(detail, privacy: .public)")
        } else {
            Self.log.notice("learned \(kept.count) of \(self.lines.count) lines")
        }
    }

    /// The line being sung (-1 before the first) and how many of its words, at the player's position `position`.
    func current(at position: Double) -> (index: Int, sung: Int) {
        let t = position - nudge + Self.lead
        let i = LyricsTime.lineAt(lines, t)
        return (i, i >= 0 ? LyricsTime.wordsAt(lines[i], t) : 0)
    }

    /// Seconds until the next word or line is due, at the player's position `position`; nil after the last.
    func untilNextChange(at position: Double) -> Double? {
        let t = position - nudge + Self.lead
        let i = LyricsTime.lineAt(lines, t)
        if i >= 0, let w = lines[i].words.first(where: { $0.t > t }) { return w.t - t }
        return i + 1 < lines.count ? lines[i + 1].t - t : nil
    }
}
