import AppKit
import LytCore
import Observation

/// Spotify's queue for the shelf, with covers, kept fresh while the shelf shows it.
@MainActor
@Observable
final class UpNextStore {
    let account: SpotifyAccount
    private(set) var items: [SpotifyAccount.Upcoming] = []
    /// Set once a read has come back, so an empty queue can be told apart from one still loading.
    private(set) var loaded = false
    @ObservationIgnored private var covers: [URL: NSImage] = [:]
    private var coverTick = 0
    @ObservationIgnored private let player: PlayerBridge

    init(account: SpotifyAccount, player: PlayerBridge) {
        self.account = account
        self.player = player
        // the demo shows a made-up queue, with no sign-in and nothing sent
        if DemoSong.on {
            items = [("Paper Lanterns", "Harbour Lights", 214), ("Slow Tide", "Mira Vale", 187), ("Northbound", "The Long Weekends", 243),
                     ("Glass Rooms", "Harbour Lights", 201), ("Last Ferry", "Odette Ray", 229), ("Static Hymn", "Mira Vale", 196)]
                .enumerated().map { k, t in
                    // covers: the Rain style's window views (Unsplash photos), already in the app
                    let photo = ["harbour", "fog-street", "train", "city-dusk", "bridge", "forest"][k]
                    return SpotifyAccount.Upcoming(id: "\(k):demo", uri: "demo:\(k)", title: t.0, artist: t.1,
                                                   cover: Bundle.main.url(forResource: photo, withExtension: "jpg", subdirectory: "RainViews"),
                                                   duration: t.2)
                }
            for url in items.compactMap(\.cover) { covers[url] = Self.square(NSImage(contentsOf: url)) }
            loaded = true
        }
    }

    /// The middle square of a wide photo, small, for a sleeve.
    private static func square(_ image: NSImage?) -> NSImage? {
        guard let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let side = min(cg.width, cg.height)
        guard let crop = cg.cropping(to: CGRect(x: (cg.width - side) / 2, y: (cg.height - side) / 2, width: side, height: side)) else { return nil }
        return NSImage(cgImage: crop, size: NSSize(width: 260, height: 260))
    }

    /// Signed in, or showing the demo's queue.
    var ready: Bool { DemoSong.on || account.state == .signedIn }

    func cover(_ u: SpotifyAccount.Upcoming) -> NSImage? {
        _ = coverTick
        return u.cover.flatMap { covers[$0] }
    }

    func refresh() async {
        guard !DemoSong.on, let q = await account.queue() else { return }
        items = Array(q.prefix(20))
        loaded = true
        for url in items.compactMap(\.cover) where covers[url] == nil {
            guard let (data, _) = try? await URLSession.shared.data(from: url), let img = NSImage(data: data) else { continue }
            covers[url] = img
            coverTick += 1
        }
    }

    /// Skips forward to the `index`th song in the queue, so the songs after it stay queued.
    func play(_ index: Int) {
        Task {
            for _ in 0...index {
                player.send(.next, to: .spotify)
                try? await Task.sleep(for: .milliseconds(250))
            }
            try? await Task.sleep(for: .seconds(1))
            await refresh()
        }
    }
}
