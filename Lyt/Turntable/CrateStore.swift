import AppKit
import LytCore
import Observation

/// Records played lately, with a small copy of each cover, kept in Application Support so the crate survives a restart.
@MainActor
@Observable
final class CrateStore {
    private(set) var crate = Crate()
    @ObservationIgnored private var thumbs: [String: NSImage] = [:]
    /// The cover last saved for the record on top, to notice when the player hands over a corrected one.
    @ObservationIgnored private var savedArt: [String: NSImage] = [:]
    @ObservationIgnored private let player: PlayerBridge
    @ObservationIgnored private let dir: URL
    @ObservationIgnored private var file: URL { dir.appendingPathComponent("crate.json") }

    init(player: PlayerBridge) {
        self.player = player
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        // the demo keeps its crate in a fresh temporary folder: your own records never show in it
        dir = DemoSong.on ? FileManager.default.temporaryDirectory.appendingPathComponent("lyt-demo-crate-\(UUID().uuidString)", isDirectory: true)
                          : base.appendingPathComponent("io.github.tsk78.lyt/crate", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if !DemoSong.on, let data = try? Data(contentsOf: file), let c = try? JSONDecoder().decode(Crate.self, from: data) { crate = c }
        if DemoSong.on { capture() }
        follow()
    }

    func thumb(_ r: Crate.Record) -> NSImage? {
        if let t = thumbs[r.id] { return t }
        let t = NSImage(contentsOf: thumbURL(r.id))
        thumbs[r.id] = t
        return t
    }

    private func thumbURL(_ id: String) -> URL {
        dir.appendingPathComponent(id.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined() + ".jpg")
    }

    private func follow() {
        withObservationTracking {
            _ = player.artKey
            _ = player.now?.title
        } onChange: { [weak self] in
            Task { @MainActor in self?.capture(); self?.follow() }
        }
    }

    /// Puts the playing song on top once its cover is in.
    private func capture() {
        guard let n = player.now, let art = player.art else { return }
        let r = Crate.Record(player: n.player.rawValue, trackID: n.trackID, title: n.title, artist: n.artist, album: n.album)
        // a record already on top is saved again when its title or cover changes: the player can name a new song
        // with the last one's details for a moment
        guard player.artKey == r.id, crate.records.first != r || savedArt[r.id] !== art else { return }
        savedArt = [r.id: art]
        if let jpg = Self.jpeg(art, side: 260) {
            try? jpg.write(to: thumbURL(r.id))
            thumbs[r.id] = NSImage(data: jpg)
        }
        for gone in crate.add(r) {
            try? FileManager.default.removeItem(at: thumbURL(gone.id)); thumbs[gone.id] = nil
        }
        if let data = try? JSONEncoder().encode(crate) { try? data.write(to: file) }
    }

    private static func jpeg(_ image: NSImage, side: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        return rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])
    }
}
