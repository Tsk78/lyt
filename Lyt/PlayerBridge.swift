import AppKit
import LytCore
import Observation
import os

/// Follows Spotify and Music: what's playing, where it is, its cover, and whether we're allowed to ask.
///
/// Both players announce changes with a distributed notification, which wakes us straight away; a poll keeps the
/// position honest in between and catches seeks, which neither player announces: every 2 s, or every 0.5 s while
/// lyrics are on screen (`wantsFastPolling`). Players are only ever asked when they're already running, so Lyt
/// never launches one.
@MainActor
@Observable
final class PlayerBridge {
    enum Access: Equatable { case unknown, granted, denied }

    private(set) var now: NowPlaying?
    private(set) var art: NSImage?
    /// Colours picked from the current cover.
    private(set) var artColors: (primary: RGB, secondary: RGB)?
    /// Which song `art` belongs to ("player:trackID"); it can lag a moment behind `now` while a new cover loads.
    private(set) var artKey: String?
    private(set) var running: Set<Player> = []
    private(set) var access: [Player: Access] = [:]

    /// A jump in the song: someone seeked in the player, or Lyt asked for one.
    struct Seek: Equatable {
        /// Where the song was, as far as we knew, and where it is now (song seconds).
        let from: Double, to: Double
        /// Clicks or taps made since then used a position that may have been before the jump.
        let unsureSince: Date
        let ours: Bool
    }
    /// The latest seek. Written only when there is one, so watching it costs nothing in between.
    private(set) var lastSeek: Seek?

    /// Asked twice a second: true while something shows lyrics, so seeks get noticed within 0.5 s.
    @ObservationIgnored var wantsFastPolling: (() -> Bool)?

    @ObservationIgnored private let runner = ScriptRunner()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var artFor: String?
    @ObservationIgnored private var refreshing = false
    /// When the last read was asked for, and when the last one that arrived was.
    @ObservationIgnored private var lastAsked = Date.distantPast
    @ObservationIgnored private var lastArrived = Date.distantPast
    @ObservationIgnored private var polledFast = false
    /// When Lyt last moved the song itself: reads asked before that are out of date.
    @ObservationIgnored private var movedLocally = Date.distantPast
    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "player")
    static let fastInterval = 0.5
    /// Testing only (LYT_DEBUG_FAST_POLL): read every 0.5 s even with no lyrics on screen, to measure the cost.
    private static let alwaysFast = ProcessInfo.processInfo.environment["LYT_DEBUG_FAST_POLL"] != nil
    static let slowInterval = 2.0

    init() {
        if DemoSong.on {
            running = [.spotify]; access = [.spotify: .granted]
            now = DemoSong.nowPlaying(position: DemoSong.start ?? 0, playing: true)
            let cover = DemoSong.cover()
            art = cover; artColors = Self.colors(of: cover); artKey = "\(Player.spotify.rawValue):lyt-demo"
            return
        }
        for name in ["com.spotify.client.PlaybackStateChanged", "com.apple.Music.playerInfo"] {
            DistributedNotificationCenter.default().addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didLaunchApplicationNotification, NSWorkspace.didTerminateApplicationNotification] {
            ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refresh() }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.fastInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        refresh()
    }

    var isPlaying: Bool { now?.playing ?? false }

    /// Forget Lyt's Automation permission for both players, so macOS asks afresh next time.
    func askPermissionAgain() {
        // one reset covers both players: Automation permission is per app, listed per player
        let reset = Process()
        reset.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        reset.arguments = ["reset", "AppleEvents", Bundle.main.bundleIdentifier ?? "io.github.tsk78.lyt"]
        try? reset.run()
        reset.waitUntilExit()
        access = [:]
        refresh()
    }

    func send(_ control: Control) {
        guard let player = now?.player ?? running.first else { return }
        send(control, to: player)
    }

    func send(_ control: Control, to player: Player) {
        if DemoSong.on, let n = now {
            let at = n.position(at: Date())
            switch control {
            case .playPause: now = DemoSong.nowPlaying(position: at, playing: !n.playing)
            case .play: now = DemoSong.nowPlaying(position: at, playing: true)
            case .pause: now = DemoSong.nowPlaying(position: at, playing: false)
            case .previous: now = DemoSong.nowPlaying(position: 0, playing: n.playing)
            case .next: now = DemoSong.nowPlaying(position: 0, playing: n.playing)
            case .seek(let s): moveLocally(to: s)
            case .skip(let s): moveLocally(by: Double(s))
            case .playTrack: break
            }
            return
        }
        if player == now?.player {
            switch control {
            case .seek(let s): moveLocally(to: s)
            case .skip(let s): moveLocally(by: Double(s))
            default: break
            }
        }
        Task {
            _ = await runner.run(player.controlScript(control))
            refresh()
        }
    }

    /// Every 0.5 s: read the player if lyrics are showing, or if the slow interval has passed.
    private func tick() {
        let fast = Self.alwaysFast || wantsFastPolling?() == true
        if fast != polledFast {
            polledFast = fast
            Self.log.notice("reading the player every \(fast ? Self.fastInterval : Self.slowInterval, format: .fixed(precision: 1)) s")
        }
        let interval = fast ? Self.fastInterval : Self.slowInterval
        // a little early, so a timer that fires a hair late doesn't skip a whole beat
        if Date().timeIntervalSince(lastAsked) >= interval - 0.1 { refresh() }
    }

    func refresh() {
        guard !refreshing, !DemoSong.on else { return }
        let open = Set(Player.allCases.filter { p in
            NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == p.bundleID }
        })
        // only write what changed: every write wakes everything watching it
        if open != running { running = open }
        guard !open.isEmpty else { update(nil); return }

        refreshing = true
        let asked = Date()
        lastAsked = asked
        Task {
            var found: [NowPlaying] = []
            for player in Player.allCases where open.contains(player) {
                let result = await runner.run(player.stateScript)
                switch result {
                case .success(let reply):
                    if access[player] != .granted { access[player] = .granted }
                    if let n = NowPlaying.parse(reply, from: player) { found.append(n) }
                case .failure(let error):
                    // -1743: the person said no (or hasn't been asked yet and the prompt was refused)
                    if error.code == -1743, access[player] != .denied { access[player] = .denied }
                }
            }
            refreshing = false
            // Lyt moved the song while this read was on its way: it says where the song was before
            guard asked >= movedLocally else { return }
            update(NowPlaying.pick(found, previous: now?.player), asked: asked)
        }
    }

    private func update(_ n: NowPlaying?, asked: Date = Date()) {
        // `now` isn't rewritten while reads match it, so its readAt can be old: this is the read before this one
        let previousRead = lastArrived
        lastArrived = asked
        if let n, let old = now {
            switch SeekDetector.judge(previous: old, read: n) {
            case .steady:
                // where we said it would be: keep predicting from the last read, and wake nobody
                var same = n
                same.position = old.position; same.readAt = old.readAt
                if same == old { return }
                now = n
            case .drift, .newSong:
                now = n
            case .seek(let from, let to):
                now = n
                // the jump happened after the previous read was asked, so marks since then may be on the wrong side of it
                lastSeek = Seek(from: from, to: to, unsureSince: max(previousRead, old.readAt), ours: false)
                Self.log.notice("seek: \(from, format: .fixed(precision: 1)) → \(to, format: .fixed(precision: 1)) s")
            }
        } else if n != now {
            now = n
        }
        guard let n else {
            if art != nil { art = nil }
            if artColors != nil { artColors = nil }
            if artKey != nil { artKey = nil }
            artFor = nil
            return
        }
        let key = "\(n.player.rawValue):\(n.trackID)"
        // Spotify can report a new song's id while still giving the last song's cover link (and title) for a read or
        // two, so the cover is loaded again whenever the link changes, not only when the song does
        let source = "\(key)|\(n.artworkURL?.absoluteString ?? "\(n.artist)|\(n.album)")"
        guard source != artFor else { return }
        artFor = source
        Task { await loadArt(for: n, key: key, source: source) }
    }

    /// Lyt asked the player to seek: show the new spot now, rather than at the next read.
    private func moveLocally(to target: Double) {
        guard var n = now else { return }
        let from = n.position(at: Date())
        n.position = min(max(0, target), n.duration > 0 ? n.duration : .infinity)
        n.readAt = Date()
        movedLocally = n.readAt
        now = n
        lastSeek = Seek(from: from, to: n.position, unsureSince: n.readAt, ours: true)
        Self.log.notice("seek (ours): \(from, format: .fixed(precision: 1)) → \(n.position, format: .fixed(precision: 1)) s")
    }

    private func moveLocally(by seconds: Double) {
        guard let n = now else { return }
        moveLocally(to: n.position(at: Date()) + seconds)
    }

    private func loadArt(for n: NowPlaying, key: String, source: String) async {
        var image: NSImage?
        if let url = n.artworkURL {
            image = await Self.fetchImage(url)
        } else if n.player == .music, case .success(let data)? = await runner.runData("tell application id \"com.apple.Music\" to get raw data of artwork 1 of current track") {
            image = NSImage(data: data)
        }
        if image == nil { image = await Self.lookUpCover(artist: n.artist, album: n.album) }
        guard artFor == source else { return } // the song (or its cover) changed while we were looking
        art = image
        artColors = image.flatMap(Self.colors(of:))
        artKey = key
    }

    private static func fetchImage(_ url: URL) async -> NSImage? {
        guard let (data, _) = try? await URLSession.shared.data(from: url) else { return nil }
        return NSImage(data: data)
    }

    /// Covers for songs whose player doesn't hand one over: Apple's public iTunes Search, as the original backlit web app does.
    private static func lookUpCover(artist: String, album: String) async -> NSImage? {
        var c = URLComponents(string: "https://itunes.apple.com/search")!
        c.queryItems = [.init(name: "term", value: "\(artist) \(album)"), .init(name: "entity", value: "album"), .init(name: "limit", value: "1")]
        guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (json["results"] as? [[String: Any]])?.first,
              let small = first["artworkUrl100"] as? String,
              let big = URL(string: small.replacingOccurrences(of: "100x100", with: "600x600")) else { return nil }
        return await fetchImage(big)
    }

    /// Draw the cover at 28×28 and pick colours from it.
    private static func colors(of image: NSImage) -> (primary: RGB, secondary: RGB)? {
        let side = 28
        guard let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil),
              let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let base = ctx.data else { return nil }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: side, height: side))
        let bytes = Array(UnsafeBufferPointer(start: base.assumingMemoryBound(to: UInt8.self), count: side * side * 4))
        return ArtPalette.pair(ArtPalette.colors(rgba: bytes))
    }
}

/// Runs AppleScript off the main thread, one script at a time (NSAppleScript isn't safe to run concurrently).
final class ScriptRunner: Sendable {
    struct ScriptError: Error { let code: Int }
    private let queue = DispatchQueue(label: "lyt.applescript")

    func run(_ source: String) async -> Result<String, ScriptError> {
        await withCheckedContinuation { cont in
            queue.async {
                var info: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&info)
                if let result { cont.resume(returning: .success(result.stringValue ?? "")) }
                else { cont.resume(returning: .failure(ScriptError(code: info?[NSAppleScript.errorNumber] as? Int ?? 0))) }
            }
        }
    }

    func runData(_ source: String) async -> Result<Data, ScriptError>? {
        await withCheckedContinuation { cont in
            queue.async {
                var info: NSDictionary?
                let result = NSAppleScript(source: source)?.executeAndReturnError(&info)
                if let result { cont.resume(returning: .success(result.data)) }
                else { cont.resume(returning: .failure(ScriptError(code: info?[NSAppleScript.errorNumber] as? Int ?? 0))) }
            }
        }
    }
}
