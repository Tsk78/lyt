import AppKit
import LytCore
import QuartzCore
import os

/// The desktop vinyl on one display: a window at desktop level (under the icons, on every Space, never clicked),
/// drawing a room we rendered with the cover on the sleeve and the record spinning. Only the record moves, and
/// Core Animation turns it, so the app itself does nothing between songs.
@MainActor
final class VinylWindow: NSWindow {
    private let root = CALayer()
    private let background = CALayer()
    private let sleeve = CALayer()
    private let recordPlane = CALayer()
    private let disc = CALayer()
    private let highlight = CALayer()
    private let arm = CALayer()
    /// The line being sung: painted on the wall (in its perspective) or as subtitles.
    private let wallText = CALayer()
    private let subtitleLayer = CALayer()
    private static let wallSize = CGSize(width: 1400, height: 520)
    /// Late Night's lamp light, brightened with the beat or tinted with the cover.
    private let lampGlow = CAGradientLayer()
    /// Late Night's pile of earlier sleeves, bottom first.
    private var stack: [CALayer] = []
    private var layout: VinylLayout?
    private var loaded: String?
    private var spinning = false
    private var period = VinylSpeed.rpm33.screenPeriod
    private var frameRate: Float = 60

    private static let side = 1024.0
    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "vinyl")

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)))
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenNone]
        ignoresMouseEvents = true
        isOpaque = true
        hasShadow = false
        backgroundColor = .black
        isReleasedWhenClosed = false

        let view = NSView(frame: NSRect(origin: .zero, size: screen.frame.size))
        view.wantsLayer = true
        view.layer = root
        root.backgroundColor = .black
        for l in [background, sleeve, recordPlane, highlight, arm, lampGlow, wallText, subtitleLayer] { root.addSublayer(l) }
        wallText.anchorPoint = .zero; wallText.position = .zero
        wallText.bounds = CGRect(origin: .zero, size: Self.wallSize)
        subtitleLayer.contentsGravity = .center
        subtitleLayer.shadowOpacity = 0.6; subtitleLayer.shadowRadius = 6; subtitleLayer.shadowOffset = .zero
        lampGlow.type = .radial
        lampGlow.startPoint = CGPoint(x: 0.5, y: 0.5); lampGlow.endPoint = CGPoint(x: 1, y: 1)
        lampGlow.compositingFilter = CIFilter(name: "CIScreenBlendMode")
        lampGlow.opacity = 0
        recordPlane.addSublayer(disc)
        for l in [sleeve, recordPlane] { l.anchorPoint = .zero; l.position = .zero }
        sleeve.bounds = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        sleeve.compositingFilter = CIFilter(name: "CIMultiplyBlendMode")
        sleeve.contentsGravity = .resizeAspectFill
        sleeve.masksToBounds = true
        recordPlane.bounds = sleeve.bounds
        disc.frame = recordPlane.bounds
        highlight.compositingFilter = CIFilter(name: "CIScreenBlendMode")
        contentView = view
        place(on: screen)

        NotificationCenter.default.addObserver(forName: NSWindow.didChangeOcclusionStateNotification, object: self, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.followOcclusion() }
        }
    }

    /// Whether the window can be seen at all; nothing turns while it's covered.
    var isShowing: Bool { occlusionState.contains(.visible) }

    func place(on screen: NSScreen) {
        setFrame(screen.frame, display: false)
        root.frame = CGRect(origin: .zero, size: screen.frame.size)
        layoutLayers()
    }

    /// A scene rendered on this Mac (your own picture in the frame: `Scenes/build.py` with `LYT_FRAME_ART`) goes in
    /// Application Support/<bundle id>/Scenes/<scene>/ and is used before the one that ships with the app.
    static func sceneFolder(_ scene: String) -> URL? {
        let own = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: Bundle.main.bundleIdentifier ?? "io.github.tsk78.lyt").appending(path: "Scenes/\(scene)")
        if !DemoSong.on, FileManager.default.fileExists(atPath: own.appending(path: "scene.json").path) { return own }
        return Bundle.main.url(forResource: scene, withExtension: nil, subdirectory: "Scenes")
    }

    /// Loads a rendered scene (its layers and where things are); `clear`: without the room, over the wallpaper.
    func load(scene: String, clear: Bool) {
        let key = "\(scene)\(clear ? "-clear" : "")"
        guard key != loaded, let dir = Self.sceneFolder(scene) else { return }
        loaded = key
        isOpaque = !clear
        backgroundColor = clear ? .clear : .black
        root.backgroundColor = clear ? nil : CGColor(gray: 0, alpha: 1)
        layout = (try? Data(contentsOf: dir.appending(path: "scene.json"))).flatMap { try? JSONDecoder().decode(VinylLayout.self, from: $0) }
        func image(_ name: String) -> CGImage? {
            NSImage(contentsOf: dir.appending(path: name))?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        }
        stack.forEach { $0.removeFromSuperlayer() }
        stack = (layout?.stack ?? []).map { _ in
            let l = CALayer()
            l.anchorPoint = .zero; l.position = .zero
            l.bounds = sleeve.bounds
            l.compositingFilter = CIFilter(name: "CIMultiplyBlendMode")
            l.contentsGravity = .resizeAspectFill; l.masksToBounds = true
            l.isHidden = true
            return l
        }
        for l in stack.reversed() { root.insertSublayer(l, above: background) }
        background.contents = image(clear ? "background-clear.png" : "background.jpg")
        highlight.contents = image("highlight.png")
        arm.contents = image("arm.png")
        layoutLayers()
    }

    private func layoutLayers() {
        guard let layout else { return }
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let fill = AspectFill(aspect: layout.aspect, width: root.bounds.width, height: root.bounds.height)
        // Core Animation's y runs up (and it ignores a flipped parent for strongly tilted layers), so the picture's
        // top-left points are turned over here, and each quad starts from its bottom left: a layer's (0, 0)
        // is the bottom left of its image.
        let h = root.bounds.height
        let rect = CGRect(x: fill.offset.x, y: h - fill.offset.y - fill.scale, width: fill.scale * layout.aspect, height: fill.scale)
        for l in [background, highlight, arm] { l.frame = rect }
        func quad(_ q: [[Double]]) -> QuadMap {
            let p = q.map(fill.place).map { Point2($0.x, h - $0.y) }
            return QuadMap([p[3], p[2], p[1], p[0]])
        }
        if let q = layout.sleeve { sleeve.transform = Self.transform(quad(q)) }
        for (l, q) in zip(stack, layout.stack ?? []) { l.transform = Self.transform(quad(q)) }
        if let q = layout.wall {
            let p = q.map(fill.place).map { Point2($0.x, h - $0.y) }
            let m = QuadMap([p[3], p[2], p[1], p[0]]).transform(width: Self.wallSize.width, height: Self.wallSize.height).map { CGFloat($0) }
            wallText.transform = CATransform3D(m11: m[0], m12: m[1], m13: m[2], m14: m[3], m21: m[4], m22: m[5], m23: m[6], m24: m[7],
                                               m31: m[8], m32: m[9], m33: m[10], m34: m[11], m41: m[12], m42: m[13], m43: m[14], m44: m[15])
        }
        subtitleLayer.frame = CGRect(x: root.bounds.width * 0.1, y: root.bounds.height * 0.06, width: root.bounds.width * 0.8, height: root.bounds.height * 0.14)
        if let lamp = layout.lamp {
            let c = fill.place(lamp.center), r = lamp.radius * fill.scale
            lampGlow.frame = CGRect(x: c.x - r, y: h - c.y - r, width: r * 2, height: r * 2)
        }
        recordPlane.transform = Self.transform(quad(layout.record))
        CATransaction.commit()
    }

    private static func transform(_ m: QuadMap) -> CATransform3D {
        let t = m.transform(width: side, height: side).map { CGFloat($0) }
        return CATransform3D(m11: t[0], m12: t[1], m13: t[2], m14: t[3], m21: t[4], m22: t[5], m23: t[6], m24: t[7],
                             m31: t[8], m32: t[9], m33: t[10], m34: t[11], m41: t[12], m42: t[13], m43: t[14], m44: t[15])
    }

    /// The cover on the sleeve (nil: a plain white sleeve) and on the record's label; `earlier` covers (newest
    /// first) on the pile of sleeves, where the scene has one.
    func show(cover: CGImage?, onSleeve: Bool, earlier: [CGImage], record: (base: RGB, second: RGB, finish: VinylFinish, label: Bool)) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        sleeve.contents = onSleeve ? cover : nil
        sleeve.isHidden = !onSleeve || cover == nil || layout?.sleeve == nil
        // the newest goes on top of the pile
        for (i, l) in stack.reversed().enumerated() {
            l.contents = i < earlier.count ? earlier[i] : nil
            l.isHidden = i >= earlier.count
        }
        disc.contents = RecordArt.draw(label: record.label ? cover : nil, base: record.base, second: record.second,
                                       finish: record.finish, side: Int(Self.side), labelRatio: layout?.labelRatio ?? 0.33)
        CATransaction.commit()
    }

    /// The lamp's extra light, 0…1, in `color` (nil: hidden). Steady light needs no changes once set.
    func lamp(_ level: Double, color: RGB?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        guard let color, layout?.lamp != nil else { lampGlow.opacity = 0; CATransaction.commit(); return }
        let c = CGColor(srgbRed: color.r, green: color.g, blue: color.b, alpha: 1)
        lampGlow.colors = [c, c.copy(alpha: 0.35)!, CGColor(gray: 0, alpha: 0)]
        lampGlow.locations = [0, 0.35, 1]
        lampGlow.opacity = Float(level)
        CATransaction.commit()
    }

    /// The line being sung (nil: none), where it goes, and the scene's ink: dark by day, warm light at night.
    func lyric(_ text: String?, mode: VinylLyrics, night: Bool) {
        let wall = mode == .wall && layout?.wall != nil
        let shown = text.flatMap { $0.isEmpty ? nil : $0 }
        let target = wall ? wallText : subtitleLayer
        let other = wall ? subtitleLayer : wallText
        other.contents = nil
        let ink: NSColor = wall ? (night ? NSColor(srgbRed: 0.98, green: 0.86, blue: 0.68, alpha: 0.85) : NSColor(white: 0.12, alpha: 0.78)) : .white
        let scale = backingScaleFactor
        let size = wall ? Self.wallSize : subtitleLayer.bounds.size
        // a quick crossfade between lines
        let fade = CATransition(); fade.duration = 0.35; fade.type = .fade
        target.add(fade, forKey: "line")
        target.contents = shown.flatMap { LyricArt.draw($0, size: size, scale: wall ? 1 : scale, color: ink, serif: wall) }
        target.contentsScale = wall ? 1 : scale
    }

    // MARK: - turning

    /// Even speeding up and slowing down: the turn's curve is a parabola, so the speed changes at a steady rate and
    /// meets the steady turn (or stillness) exactly, with no jump where one ends and the other starts.
    static let speedUp = CAMediaTimingFunction(controlPoints: 1.0 / 3, 0, 2.0 / 3, 1.0 / 3)
    static let slowDown = CAMediaTimingFunction(controlPoints: 1.0 / 3, 2.0 / 3, 2.0 / 3, 1)

    /// Spin up over 2 s (or coast to a stop over 3 s) at an even rate, so the turn never jumps.
    func spin(_ on: Bool, speed: VinylSpeed, frameRate: Float) {
        let changed = speed.screenPeriod != period || frameRate != self.frameRate
        period = speed.screenPeriod; self.frameRate = frameRate
        guard on != spinning || (on && changed) else { return }
        spinning = on
        let angle = (disc.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? 0
        disc.removeAllAnimations()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let speed = -2 * .pi / period // radians a second (negative: clockwise, seen from above)
        if on {
            // ease up to speed over 0.8 s, then turn steadily
            let up = 2.0, upTurn = speed * up / 2
            disc.setValue(angle + upTurn, forKeyPath: "transform.rotation.z")
            let ease = CABasicAnimation(keyPath: "transform.rotation.z")
            ease.fromValue = angle; ease.toValue = angle + upTurn; ease.duration = up
            ease.timingFunction = Self.speedUp
            ease.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: frameRate, preferred: frameRate)
            disc.add(ease, forKey: "up")
            let loop = CABasicAnimation(keyPath: "transform.rotation.z")
            loop.fromValue = angle + upTurn; loop.toValue = angle + upTurn - 2 * .pi
            loop.duration = period; loop.repeatCount = .infinity
            loop.beginTime = disc.convertTime(CACurrentMediaTime(), from: nil) + up
            loop.fillMode = .forwards
            loop.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: frameRate, preferred: frameRate)
            disc.add(loop, forKey: "spin")
        } else {
            let down = 3.0, downTurn = speed * down / 2
            disc.setValue(angle + downTurn, forKeyPath: "transform.rotation.z")
            let ease = CABasicAnimation(keyPath: "transform.rotation.z")
            ease.fromValue = angle; ease.toValue = angle + downTurn; ease.duration = down
            ease.timingFunction = Self.slowDown
            ease.preferredFrameRateRange = CAFrameRateRange(minimum: 15, maximum: frameRate, preferred: frameRate)
            disc.add(ease, forKey: "down")
        }
        CATransaction.commit()
        followOcclusion()
    }

    /// Covered (by windows, a full-screen app, or a sleeping screen): stop the clock on everything.
    private func followOcclusion() {
        let visible = isShowing
        if visible != (root.speed != 0) {
            Self.log.notice("desktop vinyl \(visible ? "visible: turning" : "covered: stopped", privacy: .public)")
        }
        if visible, root.speed == 0 {
            let paused = root.timeOffset
            root.speed = 1; root.timeOffset = 0; root.beginTime = 0
            root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !visible, root.speed != 0 {
            let now = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0; root.timeOffset = now
        }
    }
}

/// The record's face, drawn once per cover and look: vinyl in its colour and finish, grooves and the gaps between
/// tracks, and the cover as the label (a cream label without one). The light on it comes from the highlight layer.
enum RecordArt {
    static func draw(label: CGImage?, base: RGB, second: RGB, finish: VinylFinish, side: Int, labelRatio: Double) -> CGImage? {
        let s = CGFloat(side), c = CGPoint(x: s / 2, y: s / 2), r = s / 2
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        func color(_ c: RGB, _ a: Double = 1) -> CGColor { CGColor(srgbRed: c.r, green: c.g, blue: c.b, alpha: a) }
        var seed: UInt64 = 0x9E3779B97F4A7C15
        func rand() -> CGFloat { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return CGFloat(seed >> 33) / CGFloat(1 << 31) }
        let disc = CGRect(x: 0, y: 0, width: s, height: s)

        ctx.saveGState()
        ctx.addEllipse(in: disc); ctx.clip()
        ctx.setFillColor(color(base)); ctx.fill(disc)
        switch finish {
        case .solid: break
        case .marble:
            // soft swirls of the second colour, wound round the centre like poured vinyl
            ctx.setLineCap(.round)
            for _ in 0..<70 {
                let a0 = rand() * 2 * .pi, rr = r * (0.2 + 0.8 * rand()), sweep = (0.4 + rand()) * .pi
                ctx.setStrokeColor(color(second, 0.08 + 0.22 * rand()))
                ctx.setLineWidth(s * (0.004 + 0.03 * rand()))
                ctx.addArc(center: c, radius: rr, startAngle: a0, endAngle: a0 + sweep, clockwise: false)
                ctx.strokePath()
            }
        case .splatter:
            for _ in 0..<260 {
                let p = CGPoint(x: rand() * s, y: rand() * s), d = s * 0.002 + s * 0.022 * pow(rand(), 3)
                ctx.setFillColor(color(rand() < 0.75 ? second : RGB(0.97, 0.96, 0.94), 0.85))
                ctx.fillEllipse(in: CGRect(x: p.x - d / 2, y: p.y - d / 2, width: d, height: d))
            }
        }
        // grooves: fine darker and lighter rings over the colour, and a few wider gaps between tracks
        let inner = r * labelRatio * 1.12, outer = r * 0.97
        let gaps = (0..<5).map { _ in inner + (outer - inner) * (0.15 + 0.8 * rand()) }
        ctx.setLineWidth(1)
        var rr = inner
        while rr < outer {
            let gap = gaps.contains { abs($0 - rr) < 3 }
            ctx.setStrokeColor(gap ? CGColor(gray: 1, alpha: 0.07) : CGColor(gray: 0, alpha: 0.12 + 0.18 * rand()))
            ctx.strokeEllipse(in: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2))
            rr += 1.6
        }
        ctx.restoreGState()
        // the edge
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.08)); ctx.setLineWidth(2)
        ctx.strokeEllipse(in: disc.insetBy(dx: 1, dy: 1))
        // the label
        let lr = r * labelRatio
        let labelRect = CGRect(x: c.x - lr, y: c.y - lr, width: lr * 2, height: lr * 2)
        ctx.saveGState()
        ctx.addEllipse(in: labelRect); ctx.clip()
        if let label {
            ctx.draw(label, in: labelRect)
        } else {
            ctx.setFillColor(CGColor(srgbRed: 0.93, green: 0.89, blue: 0.80, alpha: 1)); ctx.fill(labelRect)
        }
        ctx.restoreGState()
        // spindle hole
        ctx.setFillColor(CGColor(gray: 0.02, alpha: 1))
        ctx.fillEllipse(in: CGRect(x: c.x - s * 0.007, y: c.y - s * 0.007, width: s * 0.014, height: s * 0.014))
        return ctx.makeImage()
    }
}

/// One lyric line drawn to an image: centred, wrapped, as large as fits.
enum LyricArt {
    static func draw(_ text: String, size: CGSize, scale: CGFloat, color: NSColor, serif: Bool) -> CGImage? {
        let w = Int(size.width * scale), h = Int(size.height * scale)
        guard w > 0, h > 0, let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        ctx.scaleBy(x: scale, y: scale)
        let para = NSMutableParagraphStyle(); para.alignment = .center; para.lineBreakMode = .byWordWrapping
        var pt = size.height * 0.26
        var attr = NSAttributedString()
        var rect = CGRect.zero
        while pt > 10 {
            let font: NSFont = serif
                ? NSFont(descriptor: NSFont.systemFont(ofSize: pt, weight: .semibold).fontDescriptor.withDesign(.serif) ?? NSFont.systemFont(ofSize: pt).fontDescriptor, size: pt) ?? .systemFont(ofSize: pt)
                : .systemFont(ofSize: pt, weight: .semibold)
            attr = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: para])
            rect = attr.boundingRect(with: CGSize(width: size.width * 0.94, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin])
            if rect.height <= size.height * 0.92 { break }
            pt *= 0.9
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        attr.draw(with: CGRect(x: size.width * 0.03, y: (size.height - rect.height) / 2, width: size.width * 0.94, height: rect.height),
                  options: [.usesLineFragmentOrigin])
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }
}
