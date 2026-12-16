import AppKit
import ApplicationServices
import LytCore
import os

/// Learns a song's timing from Spotify's own lyrics view. When Lyt only has plain (or partly learned) lyrics and
/// Spotify is playing with its lyrics showing, Lyt reads Spotify's window through the Accessibility API, notices
/// each time the highlighted line moves on, matches that line to its own, and pins it at that moment: one listen
/// with Spotify's lyrics open times the whole song.
///
/// Spotify's window is found by Lyt's own lyrics: the element of Spotify's window that holds the most of them is the
/// lyrics list. The highlighted line is the one that looks like no other (its page classes): lines sung look one
/// way, lines to come another. Nothing is sent anywhere or written down except the timing it learns; Spotify's text
/// isn't logged.
@MainActor
final class SpotifyLyricsReader {
    enum Status: Equatable {
        case off
        /// Lyt isn't allowed to read other apps yet.
        case needsPermission
        /// Following along isn't needed now (no Spotify, not playing, or the lyrics already have timing).
        case idle
        /// Spotify is playing, but no lyrics view showing the song's lines was found.
        case noLyricsView
        /// Following Spotify's highlighted line; how many lines it has timed this song.
        case following(Int)
    }

    private(set) var status: Status = .off {
        didSet {
            guard status != oldValue else { return }
            lyrics.spotifyNote = note
            Self.log.notice("following Spotify: \(String(describing: self.status), privacy: .public)")
        }
    }

    private let settings: AppSettings
    private let player: PlayerBridge
    private let lyrics: LyricsService
    private var timer: Timer?
    nonisolated fileprivate static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "spotify")
    nonisolated private static let spotifyID = "com.spotify.client"

    // what's been found in Spotify's window
    private var app: AXUIElement?
    private var appPID: pid_t = 0
    private var list: AXUIElement?
    private var searching = false
    private var lastSearch = Date.distantPast
    private var lastActive: Int?
    private var lastLyt: Int?
    private var song: String?
    private var timed = 0
    private var saidNoHighlight = false
    /// Spotify's rows lined up with Lyt's lines (nil where a row has no line), and the row seen last tick.
    private var rowMap: [Int?]?
    private var seen: Int?

    init(settings: AppSettings, player: PlayerBridge, lyrics: LyricsService) {
        self.settings = settings
        self.player = player
        self.lyrics = lyrics
        timer = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    // MARK: - Spotify's launch flag

    /// The flag that makes Spotify's page readable: Chromium, which draws it, otherwise keeps its text to itself.
    nonisolated static let readableFlag = "--force-renderer-accessibility"

    /// Whether Spotify is running, and if so whether it was started with `readableFlag`.
    enum SpotifyLaunch { case notRunning, plain, readable }

    nonisolated static func spotifyLaunch() -> SpotifyLaunch {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: spotifyID).first else { return .notRunning }
        return arguments(of: app.processIdentifier).contains(readableFlag) ? .readable : .plain
    }

    /// A process's launch arguments, from the kernel (KERN_PROCARGS2: argc, the path, then the arguments).
    nonisolated private static func arguments(of pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return [] }
        let argc = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        var parts: [String] = []
        var k = 4
        // skip the executable path and the padding after it
        while k < size, buf[k] != 0 { k += 1 }
        while k < size, buf[k] == 0 { k += 1 }
        while k < size, parts.count < argc {
            let start = k
            while k < size, buf[k] != 0 { k += 1 }
            parts.append(String(decoding: buf[start..<k], as: UTF8.self))
            k += 1
        }
        return Array(parts.dropFirst()) // argv[0] is the program
    }

    /// Quits Spotify if it's running and opens it again with `readableFlag`.
    static func restartSpotifyReadable() async {
        if let app = NSRunningApplication.runningApplications(withBundleIdentifier: spotifyID).first {
            app.terminate()
            for _ in 0..<50 where !app.isTerminated { try? await Task.sleep(for: .milliseconds(100)) }
        }
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: spotifyID) else { return }
        let config = NSWorkspace.OpenConfiguration()
        config.arguments = [readableFlag]
        config.activates = false
        _ = try? await NSWorkspace.shared.openApplication(at: url, configuration: config)
        log.notice("restarted Spotify so its lyrics can be read")
    }

    private var note: String? {
        switch status {
        case .following(let n): n == 0 ? "following Spotify's lyrics…" : "timed \(n) lines from Spotify's lyrics"
        case .needsPermission: "allow Lyt in Accessibility to follow Spotify's lyrics"
        case .noLyricsView: "show Spotify's lyrics to time this song"
        case .off, .idle: nil
        }
    }

    // MARK: - each tick

    private func tick() {
        guard settings.prefs.lyrics.learnFromSpotify else { status = .off; return }
        guard let now = player.now, now.player == .spotify, now.playing, lyrics.canLearn else {
            status = .idle; return
        }
        guard AXIsProcessTrusted() else { status = .needsPermission; return }
        if song != lyrics.songKey {
            song = lyrics.songKey; list = nil; lastActive = nil; lastLyt = nil; timed = 0
            lastSearch = .distantPast; saidNoHighlight = false; rowMap = nil; seen = nil
        }
        guard let app = spotify() else { status = .idle; return }
        if let l = list, !AX.alive(l) { list = nil }
        guard let list else {
            status = .noLyricsView
            search(app)
            return
        }
        status = .following(timed)
        guard let (active, text, rows) = highlighted(in: list) else { return }
        // a highlight counts once it has held for two reads: one read can catch it mid-move
        defer { seen = active }
        guard active == seen, active != lastActive else { return }
        lastActive = active
        let position = now.position(at: Date()) - 0.375 // it moved between the read before last and the last one
        if rowMap?.count != rows.count { rowMap = mapRows(rows) }
        // Spotify may split a line Lyt keeps whole: its second half doesn't move Lyt's line start
        guard let line = rowMap?[active] ?? match(text, after: lastLyt, at: position), line != lastLyt else { return }
        lastLyt = line
        lyrics.fromSpotify(line: line, at: position)
        timed += 1
        status = .following(timed)
        Self.log.notice("line \(line) timed from Spotify at \(position, format: .fixed(precision: 1)) s")
    }

    private func spotify() -> AXUIElement? {
        guard let running = NSRunningApplication.runningApplications(withBundleIdentifier: Self.spotifyID).first else {
            app = nil; return nil
        }
        if app == nil || appPID != running.processIdentifier {
            let a = AXUIElementCreateApplication(running.processIdentifier)
            // Spotify draws with Chromium, which only builds its accessibility tree when asked
            AXUIElementSetAttributeValue(a, "AXManualAccessibility" as CFString, kCFBooleanTrue)
            AXUIElementSetAttributeValue(a, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
            app = a
            appPID = running.processIdentifier
            list = nil
        }
        return app
    }

    // MARK: - finding the lyrics list

    /// Looks through Spotify's window for the lyrics list, in the background (a big window takes a while), at most
    /// once every 2 s.
    private func search(_ app: AXUIElement) {
        guard !searching, Date().timeIntervalSince(lastSearch) > 2 else { return }
        searching = true
        lastSearch = Date()
        let wanted = lyrics.lines.map { Self.norm($0.text) }.filter { $0.count >= 4 }
        let key = song
        // ask again each time: Spotify may have started, or rebuilt its window, since the last ask
        AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        AXUIElementSetAttributeValue(app, "AXEnhancedUserInterface" as CFString, kCFBooleanTrue)
        let box = AXBox(app)
        Task.detached(priority: .utility) {
            let found = AX.findList(in: box.e, wanted: wanted)
            await MainActor.run {
                self.searching = false
                guard self.song == key, let found else { return }
                self.list = found.e
            }
        }
    }

    // MARK: - the highlighted line

    /// Which of the list's lines is highlighted, and its text: the line that looks like no other line in the list
    /// (lines sung share one look, lines to come another).
    private func highlighted(in list: AXUIElement) -> (Int, String, [AXUIElement])? {
        let rows = AX.children(list)
        guard rows.count >= 3 else { return nil }
        let looks = rows.map { AX.looks($0) }
        var counts: [String: Int] = [:]
        for l in looks { counts[l, default: 0] += 1 }
        let unique = looks.indices.filter { counts[looks[$0]] == 1 && !looks[$0].isEmpty }
        // of the lone looks (a footer may be one too), the one followed by lines that look alike, else the last
        let pick = unique.last { i in i + 2 < rows.count && looks[i + 1] == looks[i + 2] } ?? unique.last
        guard let i = pick, let t = AX.deepText(rows[i]) else {
            if !saidNoHighlight {
                saidNoHighlight = true
                Self.log.notice("Spotify's lyrics list has \(rows.count) rows in \(counts.count) looks; no one row stands out")
            }
            return nil
        }
        return (i, t, rows)
    }

    // MARK: - matching Spotify's line to Lyt's

    /// Spotify's rows lined up with Lyt's lines, in order: the pairing with the most likeness in total, each row
    /// paired with at most one line and never out of order, so a line repeated through the song maps by position.
    private func mapRows(_ rows: [AXUIElement]) -> [Int?] {
        let a = rows.map { Set(Self.norm(AX.deepText($0) ?? "").split(separator: " ")) }
        let b = lyrics.lines.map { Set(Self.norm($0.text).split(separator: " ")) }
        func sim(_ i: Int, _ j: Int) -> Double {
            guard !a[i].isEmpty, !b[j].isEmpty else { return 0 }
            let s = Double(a[i].intersection(b[j]).count) / Double(a[i].union(b[j]).count)
            return s >= 0.4 ? s : 0
        }
        let n = a.count, m = b.count
        var best = Array(repeating: Array(repeating: 0.0, count: m + 1), count: n + 1)
        for i in stride(from: n - 1, through: 0, by: -1) {
            for j in stride(from: m - 1, through: 0, by: -1) {
                let s = sim(i, j)
                best[i][j] = max(best[i + 1][j], best[i][j + 1], s > 0 ? s + best[i + 1][j + 1] : 0)
            }
        }
        var map = [Int?](repeating: nil, count: n)
        var i = 0, j = 0
        while i < n, j < m {
            let s = sim(i, j)
            if s > 0, best[i][j] == s + best[i + 1][j + 1] { map[i] = j; i += 1; j += 1 }
            else if best[i][j] == best[i + 1][j] { i += 1 }
            else { j += 1 }
        }
        Self.log.notice("lined up \(map.compactMap { $0 }.count) of Spotify's \(n) rows with Lyt's \(m) lines")
        return map
    }

    /// The Lyt line that reads like `text`: the next one after the last match if it fits, else the fitting line
    /// nearest where the song is now.
    private func match(_ text: String, after last: Int?, at position: Double) -> Int? {
        let words = Set(Self.norm(text).split(separator: " "))
        guard !words.isEmpty else { return nil }
        let lines = lyrics.lines
        let fits = lines.indices.filter { i in
            let w = Set(Self.norm(lines[i].text).split(separator: " "))
            return !w.isEmpty && Double(words.intersection(w).count) / Double(words.union(w).count) >= 0.5
        }
        guard !fits.isEmpty else { return nil }
        if let last, let next = fits.first(where: { $0 >= last }), next - last <= 3 { return next }
        return fits.min { abs(lines[$0].t - position) < abs(lines[$1].t - position) }
    }

    /// For comparing lines: loose Latin words (see `Romanise.looseWords`), joined.
    nonisolated static func norm(_ s: String) -> String { Romanise.looseWords(s).joined(separator: " ") }
}

// MARK: - accessibility

/// An AXUIElement handed between threads (the Accessibility API may be called from any thread).
private struct AXBox: @unchecked Sendable {
    let e: AXUIElement
    init(_ e: AXUIElement) { self.e = e }
}

/// AXUIElement as a dictionary key.
private struct AXKey: Hashable {
    let e: AXUIElement
    static func == (a: Self, b: Self) -> Bool { CFEqual(a.e, b.e) }
    func hash(into h: inout Hasher) { h.combine(CFHash(e)) }
}

private enum AX {
    static func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
        var v: AnyObject?
        return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }

    static func children(_ e: AXUIElement) -> [AXUIElement] { attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] }

    static func alive(_ e: AXUIElement) -> Bool { attr(e, kAXRoleAttribute) != nil }

    static func text(of e: AXUIElement) -> String? {
        guard (attr(e, kAXRoleAttribute) as? String) == kAXStaticTextRole else { return nil }
        return (attr(e, kAXValueAttribute) as? String) ?? (attr(e, kAXTitleAttribute) as? String)
    }

    /// All the text in an element and its first few levels, joined.
    static func deepText(_ e: AXUIElement) -> String? {
        var parts: [String] = []
        var stack = [(e, 0)]
        while let (x, d) = stack.popLast() {
            if let t = text(of: x) { parts.append(t) }
            if d < 5 { for c in children(x).reversed() { stack.append((c, d + 1)) } }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// A row's look: its page classes and those of its first few descendants.
    static func looks(_ e: AXUIElement) -> String {
        var out: [String] = []
        var stack = [(e, 0)]
        while let (x, d) = stack.popLast(), out.count < 6 {
            if let c = attr(x, "AXDOMClassList") as? [String] { out.append(c.sorted().joined(separator: ".")) }
            if d < 3 { for c in children(x).prefix(3) { stack.append((c, d + 1)) } }
        }
        return out.joined(separator: "|")
    }

    /// The element of Spotify's windows holding the most of this song's lines (at least 3): each line's text counts
    /// for its 8 nearest ancestors, and of the ancestors tied on the most, the one with the most children is the list.
    static func findList(in app: AXUIElement, wanted: [String]) -> AXBox? {
        let exact = Set(wanted)
        let wantedWords = wanted.map { Set($0.split(separator: " ")) }
        func isLine(_ t: String) -> Bool {
            let n = SpotifyLyricsReader.norm(t)
            if exact.contains(n) { return true }
            let w = Set(n.split(separator: " "))
            guard w.count >= 2 else { return false }
            return wantedWords.contains { Double(w.intersection($0).count) / Double(w.union($0).count) >= 0.6 }
        }
        let windows = attr(app, kAXWindowsAttribute) as? [AXUIElement] ?? []
        var counts: [AXKey: Int] = [:]
        var stack: [(AXUIElement, [AXUIElement])] = windows.map { ($0, []) }
        var seen = 0, texts = 0, matched = 0
        while let (e, up) = stack.popLast(), seen < 60000 {
            seen += 1
            if let t = text(of: e) {
                texts += 1
                if isLine(t) {
                    matched += 1
                    for a in up { counts[AXKey(e: a), default: 0] += 1 }
                }
            }
            let chain = Array((up + [e]).suffix(8))
            for c in children(e).reversed() { stack.append((c, chain)) }
        }
        let best = counts.filter { $0.value >= 3 }.max { a, b in
            a.value != b.value ? a.value < b.value : children(a.key.e).count < children(b.key.e).count
        }
        let result = best.map { "found (\($0.value) lines, \(children($0.key.e).count) rows)" } ?? "not found"
        SpotifyLyricsReader.log.notice("searched Spotify: \(windows.count) window(s), \(seen) elements, \(texts) texts, \(matched) of this song's lines; list \(result, privacy: .public)")
        return best.map { AXBox($0.key.e) }
    }
}
