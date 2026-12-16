import AppKit
import LytCore
import Observation
import os

/// Keeps the screen saver's folder up to date: the song, its cover and its timed lines. Writes only when something new
/// happens (a song, play or pause, a seek, the lyrics arriving), and only while the screen saver is installed.
@MainActor
final class SaverExport {
    private let player: PlayerBridge
    private let lyrics: LyricsService
    private let folder = SaverFeed.folder(home: NSHomeDirectory())
    private var last: SaverFeed?
    private var coverFor: String?

    static var installed: Bool {
        FileManager.default.fileExists(atPath: NSHomeDirectory() + "/Library/Screen Savers/Lyt.saver")
    }

    init(player: PlayerBridge, lyrics: LyricsService) {
        self.player = player
        self.lyrics = lyrics
        follow()
    }

    private func follow() {
        withObservationTracking {
            write()
        } onChange: { [weak self] in
            Task { @MainActor in self?.follow() }
        }
    }

    func write(force: Bool = false) {
        guard let n = player.now else { _ = player.art; _ = lyrics.lines; return }
        // the lines on the player's clock: LyricsService shows line i once position - nudge + lead reaches t
        let shift = lyrics.nudge - LyricsService.lead
        let lines = lyrics.lines.map { SaverFeed.Line(t: $0.t + shift, text: $0.text) }
        let key = player.artKey
        let feed = SaverFeed(title: n.title, artist: n.artist, album: n.album, duration: n.duration, position: n.position,
                             readAt: n.readAt, playing: n.playing, coverID: player.art == nil ? nil : key, lines: lines)
        // testing only: LYT_DEBUG_SAVER=1 writes even before the screen saver is installed
        guard force || Self.installed || ProcessInfo.processInfo.environment["LYT_DEBUG_SAVER"] != nil else { return }
        let changed = last.map({ $0.differs(from: feed) }) ?? true
        Logger(subsystem: "io.github.tsk78.lyt", category: "saver").debug("saver feed: \(n.title, privacy: .public) cover \(feed.coverID != nil, privacy: .public) lines \(lines.count, privacy: .public) changed \(changed, privacy: .public)")
        guard force || changed else { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        if let art = player.art, key != coverFor, let jpg = Self.jpeg(art) {
            try? jpg.write(to: folder.appendingPathComponent("cover.jpg"), options: .atomic)
            coverFor = key
        }
        if let data = try? JSONEncoder().encode(feed) {
            try? data.write(to: folder.appendingPathComponent("now.json"), options: .atomic)
            last = feed
        }
    }

    private static func jpeg(_ image: NSImage) -> Data? {
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .jpeg, properties: [.compressionFactor: 0.85])
    }

    /// Hands the screen saver bundled with Lyt to macOS, which asks whether to install it.
    static func install() {
        guard let saver = Bundle.main.url(forResource: "Lyt", withExtension: "saver") else { return }
        NSWorkspace.shared.open(saver)
    }
}
