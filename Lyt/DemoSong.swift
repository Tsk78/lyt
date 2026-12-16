import AppKit
import LytCore

/// A made-up song for screenshots and trying Lyt without a player: our own words and our own cover, so nothing
/// anyone else made shows up. Start Lyt with `LYT_DEMO=1` (or `LYT_DEMO=<seconds>` to begin at that point).
/// Nothing is read from Spotify or Music and nothing is looked up online.
enum DemoSong {
    static let start: Double? = ProcessInfo.processInfo.environment["LYT_DEMO"].map { Double($0) ?? 0 }
    static var on: Bool { start != nil }

    static let title = "Paper Lanterns"
    static let artist = "The Night Shift"
    static let album = "Harbour Lights"
    static let duration = 212.0

    static let lrc = """
    [00:02.00]
    [00:06.00]Paper lanterns on the water
    [00:10.00]Every window holding light
    [00:14.00]You said meet me past the harbour
    [00:18.00]We could disappear tonight
    [00:22.00]
    [00:26.00]So hold on, hold on to the glow
    [00:30.00]Don't let my heart go dark below
    [00:34.00]We were dancing in the rain in Lisbon
    [00:38.00]Counting all the stars we know
    [00:42.00]
    [00:46.00]Streetlights humming in the static
    [00:50.00]Your hand warm against the cold
    [00:54.00]Every word we sang was fire
    [00:58.00]Every secret that we told
    [01:02.00]
    [01:06.00]So hold on, hold on to the glow
    [01:10.00]Don't let my heart go dark below
    [01:14.00]We were dancing in the rain in Lisbon
    [01:18.00]Counting all the stars we know
    [01:22.00]
    [01:28.00]If the city falls asleep before us
    [01:32.00]I will call you on the radio
    [01:36.00]Turn the static into chorus
    [01:40.00]Sing it soft and sing it slow
    [01:44.00]
    [01:48.00]So hold on, hold on to the glow
    [01:52.00]Don't let my heart go dark below
    [01:56.00]We were dancing in the rain in Lisbon
    [02:00.00]Counting all the stars we know
    [02:04.00]
    [02:10.00]Paper lanterns on the water
    [02:14.00]Drifting out beyond the bay
    [02:18.00]Every light we ever started
    [02:22.00]Burning bright enough to stay
    [02:26.00]
    [02:30.00]So hold on, hold on to the glow
    [02:34.00]Don't let my heart go dark below
    [02:38.00]We were dancing in the rain in Lisbon
    [02:42.00]Counting all the stars we know
    [02:46.00]Oh, oh
    [02:52.00]
    """

    static func lines() -> [LyricLine] { LyricsTime.withWords(LyricsParse.lrc(lrc)) }

    static func nowPlaying(position: Double, playing: Bool) -> NowPlaying {
        NowPlaying(player: .spotify, title: title, artist: artist, album: album, duration: duration,
                   position: min(max(0, position), duration), playing: playing, artworkURL: nil, trackID: "lyt-demo", readAt: Date())
    }

    /// The demo cover: Resources/demo-cover.jpg if it's there, else a dusk harbour of soft lanterns drawn here.
    static func cover(side: CGFloat = 1000) -> NSImage {
        if let url = Bundle.main.url(forResource: "demo-cover", withExtension: "jpg"), let image = NSImage(contentsOf: url) { return image }
        return drawnCover(side: side)
    }

    static func drawnCover(side: CGFloat) -> NSImage {
        NSImage(size: NSSize(width: side, height: side), flipped: false) { r in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let space = CGColorSpace(name: CGColorSpace.sRGB)!
            // dusk sky to dark water
            let sky = CGGradient(colorsSpace: space, colors: [
                CGColor(red: 0.07, green: 0.05, blue: 0.20, alpha: 1), CGColor(red: 0.55, green: 0.13, blue: 0.40, alpha: 1),
                CGColor(red: 0.98, green: 0.52, blue: 0.30, alpha: 1)] as CFArray, locations: [0, 0.62, 1])!
            ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: r.maxY), end: CGPoint(x: 0, y: r.height * 0.42), options: [.drawsAfterEndLocation])
            let water = CGGradient(colorsSpace: space, colors: [
                CGColor(red: 0.20, green: 0.07, blue: 0.22, alpha: 1), CGColor(red: 0.03, green: 0.03, blue: 0.08, alpha: 1)] as CFArray, locations: [0, 1])!
            ctx.saveGState(); ctx.clip(to: CGRect(x: 0, y: 0, width: r.width, height: r.height * 0.42))
            ctx.drawLinearGradient(water, start: CGPoint(x: 0, y: r.height * 0.42), end: .zero, options: [])
            ctx.restoreGState()
            // lanterns and their reflections
            let lanterns: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.62, 0.050), (0.34, 0.70, 0.038), (0.52, 0.58, 0.062), (0.70, 0.74, 0.034),
                                                           (0.84, 0.60, 0.046), (0.26, 0.50, 0.030), (0.62, 0.48, 0.028), (0.44, 0.80, 0.026)]
            for (x, y, s) in lanterns {
                let c = CGPoint(x: r.width * x, y: r.height * y), rad = r.width * s
                let glow = CGGradient(colorsSpace: space, colors: [CGColor(red: 1, green: 0.78, blue: 0.45, alpha: 0.9), CGColor(red: 1, green: 0.45, blue: 0.25, alpha: 0)] as CFArray, locations: [0, 1])!
                ctx.drawRadialGradient(glow, startCenter: c, startRadius: 0, endCenter: c, endRadius: rad * 3.2, options: [])
                ctx.setFillColor(CGColor(red: 1, green: 0.86, blue: 0.62, alpha: 1))
                ctx.fillEllipse(in: CGRect(x: c.x - rad * 0.55, y: c.y - rad * 0.7, width: rad * 1.1, height: rad * 1.4))
                // reflection, squashed and faint
                let ry = r.height * 0.42 - (c.y - r.height * 0.42) * 0.55
                guard ry > 0 else { continue }
                let rc = CGPoint(x: c.x, y: ry)
                let refl = CGGradient(colorsSpace: space, colors: [CGColor(red: 1, green: 0.7, blue: 0.45, alpha: 0.35), CGColor(red: 1, green: 0.5, blue: 0.3, alpha: 0)] as CFArray, locations: [0, 1])!
                ctx.saveGState(); ctx.translateBy(x: rc.x, y: rc.y); ctx.scaleBy(x: 1, y: 0.35)
                ctx.drawRadialGradient(refl, startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: rad * 3, options: [])
                ctx.restoreGState()
            }
            // the horizon line
            ctx.setFillColor(CGColor(red: 0.05, green: 0.03, blue: 0.10, alpha: 1))
            ctx.fill(CGRect(x: 0, y: r.height * 0.415, width: r.width, height: r.height * 0.012))
            return true
        }
    }
}
