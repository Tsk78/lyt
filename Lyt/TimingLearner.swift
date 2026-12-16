import AVFoundation
import LytCore
import Foundation
import NaturalLanguage
import Observation
import os
import Speech

/// Learns when plain lyrics are sung, from what the Mac plays: the tapped audio goes to Apple's on-device speech
/// recognition, the words it hears are matched to the lyric lines (`LyricAlign`), and the lines it finds become
/// anchors for the rest. Nothing leaves the Mac; the speech model downloads once from Apple.
///
/// Runs only while a song with plain (or partly learned) lyrics is playing and the setting is on.
@MainActor
@Observable
final class TimingLearner {
    enum Status: Equatable {
        case off
        case gettingModel          // the speech model is downloading
        case listening(heard: Int)  // words heard this song
        case unavailable(String)
    }

    private(set) var status: Status = .off {
        didSet {
            switch status {
            case .off: lyrics.learningNote = nil
            case .gettingModel: lyrics.learningNote = "getting the speech model…"
            case .listening: lyrics.learningNote = "listening for the words…"
            case .unavailable(let why): lyrics.learningNote = why
            }
        }
    }

    private let settings: AppSettings
    private let player: PlayerBridge
    private let lyrics: LyricsService
    private let audio: AudioTap
    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "learn")
    /// How late recognized words come out, on average, measured against real line timing.
    private static let lag = 0.4

    /// What's been heard this song, in song seconds.
    private var heard: [HeardWord] = []
    private var heardFor: String?
    private var session: Session?
    /// The last seek acted on.
    private var handledSeek: PlayerBridge.Seek?
    /// After a seek the player may still play a moment of the old spot: audio before this is thrown away.
    private static let settle = 0.5

    /// True while listening: the player is then read often, so a seek is noticed before it can mislead.
    var isListening: Bool { session != nil }

    /// One stretch of uninterrupted listening: from when the music plays until it pauses, seeks or the song changes.
    private final class Session {
        let song: String
        /// Song position of the first sample fed: the recognizer's times count from there.
        var start: Double?
        var fed = 0.0 // seconds fed so far
        var finishInput: (() -> Void)?
        var tasks: [Task<Void, Never>] = []
        var cancelAnalyzer: (@Sendable () async -> Void)?
        /// Words heard in this window, so they can be taken back if it turns out the song jumped under them.
        var words: [HeardWord] = []
        /// Audio before this is dropped (just after a seek).
        var listenFrom = Date.distantPast
        init(song: String) { self.song = song }
    }

    init(settings: AppSettings, player: PlayerBridge, lyrics: LyricsService, audio: AudioTap) {
        self.settings = settings; self.player = player; self.lyrics = lyrics; self.audio = audio
        observe()
        // a steady check for pauses, seeks and song changes the observers may not see
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.update() }
        }
    }

    private func observe() {
        withObservationTracking {
            _ = settings.prefs.lyrics.learnTiming
            _ = player.isPlaying
            _ = lyrics.state
            _ = lyrics.songKey
            _ = player.lastSeek
        } onChange: { [weak self] in
            Task { @MainActor in self?.update(); self?.observe() }
        }
    }

    private var wanted: Bool {
        settings.prefs.lyrics.learnTiming && player.isPlaying && lyrics.canLearn && lyrics.songKey != nil
    }

    private func update() {
        if lyrics.songKey != heardFor { heard = []; heardFor = lyrics.songKey }
        guard wanted, let song = lyrics.songKey, let now = player.now else {
            stopSession()
            audio.want(.lyrics, false)
            if case .unavailable = status {} else { status = .off }
            return
        }
        audio.want(.lyrics, true)
        if let seek = player.lastSeek, seek != handledSeek {
            handledSeek = seek
            if let s = session, s.song == song { startOver(after: seek, from: s) }
        }
        if let s = session {
            // a seek, a pause we missed, or a new song: start over from where the music is now
            let drift = s.start.map { abs(($0 + s.fed) - now.position(at: Date())) } ?? 0
            if s.song != song || drift > 4 {
                Self.log.notice("restarting: \(s.song == song ? "position jumped \(String(format: "%.1f", drift)) s" : "new song", privacy: .public)")
                stopSession()
            }
        }
        if session == nil { startSession(song: song) }
    }

    /// The song jumped: words heard since it may have jumped are on the wrong timeline, so they go, and listening
    /// starts again at the new spot. No anchor is ever laid across the jump.
    private func startOver(after seek: PlayerBridge.Seek, from s: Session) {
        // song time (old timeline) the jump could have happened at, less a little for the recognizer's timing
        let cutoff = seek.from - max(0, Date().timeIntervalSince(seek.unsureSince)) - 0.5
        let suspect = s.words.filter { $0.t > cutoff }
        if !suspect.isEmpty { heard.removeAll { w in w.t > cutoff && s.words.contains(w) } }
        Self.log.notice("seek \(seek.from, format: .fixed(precision: 1)) → \(seek.to, format: .fixed(precision: 1)) s: new listening window, \(suspect.count) word(s) dropped")
        stopSession()
        if let song = lyrics.songKey { startSession(song: song, listenFrom: Date().addingTimeInterval(seek.ours ? 0.3 : Self.settle)) }
    }

    // MARK: - speech

    /// The recognizer language: English when the lyrics clearly are; otherwise Hindi, whose model also writes
    /// Punjabi and the English lines in songs as it hears them (tested), and handles romanised lyrics.
    private func locale() -> Locale {
        let text = lyrics.lines.prefix(40).map(\.text).joined(separator: " ")
        let r = NLLanguageRecognizer()
        r.processString(text)
        if let (lang, p) = r.languageHypotheses(withMaximum: 1).first {
            if lang == .english && p > 0.8 { return Locale(identifier: "en-US") }
            // another language it's very sure of (Spanish, French…): its own model, if this Mac has one.
            // Romanised Hindi and Punjabi often look like Indonesian or Catalan at 0.6–0.85, so the bar is high.
            if p > 0.95, ![.hindi, .punjabi, .urdu, .english].contains(lang) { return Locale(identifier: lang.rawValue) }
        }
        return Locale(identifier: "hi-IN")
    }

    private func startSession(song: String, listenFrom: Date = .distantPast) {
        guard #available(macOS 26.0, *) else {
            status = .unavailable("Learning timing needs macOS 26 or later.")
            return
        }
        let s = Session(song: song)
        s.listenFrom = listenFrom
        session = s
        let wanted = locale()
        s.tasks.append(Task { [weak self] in
            await self?.run(s, locale: wanted)
        })
    }

    private func stopSession() {
        guard let s = session else { return }
        session = nil
        audio.feed.isOn = false
        s.finishInput?()
        s.tasks.forEach { $0.cancel() }
        if let cancel = s.cancelAnalyzer { Task { await cancel() } }
    }

    @available(macOS 26.0, *)
    private func run(_ s: Session, locale wanted: Locale) async {
        var found = await SpeechTranscriber.supportedLocale(equivalentTo: wanted)
        if found == nil { found = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: "hi-IN")) }
        guard let locale = found else {
            status = .unavailable("This Mac's speech recognition doesn't support this language.")
            return
        }
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange])
        do {
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                status = .gettingModel
                Self.log.notice("downloading the speech model for \(locale.identifier, privacy: .public)")
                try await request.downloadAndInstall()
            }
        } catch {
            status = .unavailable("Couldn't get the speech model: \(error.localizedDescription)")
            return
        }
        guard session === s, !Task.isCancelled else { return }

        let analyzer = SpeechAnalyzer(modules: [transcriber])
        s.cancelAnalyzer = { await analyzer.cancelAndFinishNow() }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            status = .unavailable("Speech recognition has no audio format to offer.")
            return
        }
        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        s.finishInput = { input.finish() }
        do {
            try await analyzer.start(inputSequence: stream)
        } catch {
            status = .unavailable("Speech recognition didn't start: \(error.localizedDescription)")
            return
        }
        status = .listening(heard: heard.count)
        Self.log.notice("listening for lyrics in \(locale.identifier, privacy: .public)")

        // results: words with times → song positions → anchors
        s.tasks.append(Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self, self.session === s, let start = s.start else { continue }
                    var words: [HeardWord] = []
                    for run in result.text.runs {
                        let text = String(result.text[run.range].characters).trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !text.isEmpty, let range = run.audioTimeRange else { continue }
                        words.append(HeardWord(t: start + range.start.seconds, text: text))
                    }
                    s.words.append(contentsOf: words)
                    self.heardWords(words)
                }
            } catch {
                Self.log.error("speech results ended: \(error.localizedDescription, privacy: .public)")
            }
        })

        // audio: drain the tap's feed a few times a second, convert, hand over
        audio.feed.isOn = true
        _ = audio.feed.drain()
        var converter: AVAudioConverter?
        var tapFormat: AVAudioFormat?
        while session === s, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(250))
            let (samples, rate) = audio.feed.drain()
            // just after a seek: let the player settle on the new spot first
            guard !samples.isEmpty, Date() >= s.listenFrom else { continue }
            if s.start == nil, let now = player.now {
                // the first sample was captured this long ago
                // less a steady 0.4 s: measured lines came out 0.3–0.6 s late (2026-12-15)
                s.start = now.position(at: Date()) - Double(samples.count) / rate - Self.lag
            }
            if tapFormat?.sampleRate != rate {
                tapFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)
                converter = tapFormat.flatMap { AVAudioConverter(from: $0, to: format) }
            }
            guard let tapFormat, let converter,
                  let buffer = Self.convert(samples, from: tapFormat, to: format, with: converter) else { continue }
            s.fed += Double(samples.count) / rate
            input.yield(AnalyzerInput(buffer: buffer))
        }
    }

    private static func convert(_ samples: [Float], from: AVAudioFormat, to: AVAudioFormat, with converter: AVAudioConverter) -> AVAudioPCMBuffer? {
        guard let src = AVAudioPCMBuffer(pcmFormat: from, frameCapacity: AVAudioFrameCount(samples.count)) else { return nil }
        src.frameLength = src.frameCapacity
        samples.withUnsafeBufferPointer { src.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        let capacity = AVAudioFrameCount(Double(samples.count) * to.sampleRate / from.sampleRate) + 32
        guard let dst = AVAudioPCMBuffer(pcmFormat: to, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: dst, error: &error) { _, status in
            if given { status.pointee = .noDataNow; return nil }
            given = true
            status.pointee = .haveData
            return src
        }
        return error == nil && dst.frameLength > 0 ? dst : nil
    }

    private func heardWords(_ words: [HeardWord]) {
        guard !words.isEmpty, lyrics.canLearn else { return }
        heard.append(contentsOf: words)
        heard.sort { $0.t < $1.t }
        status = .listening(heard: heard.count)
        Self.log.debug("heard: \(words.map(\.text).joined(separator: " "), privacy: .public)")
        let anchors = LyricAlign.anchors(lines: lyrics.baseLinesForLearning, heard: heard)
        lyrics.learn(anchors)
    }
}
