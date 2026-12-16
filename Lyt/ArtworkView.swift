import AppKit
import CoreImage
import QuartzCore
import SwiftUI

/// The cover, filling the window and always slowly moving: works for any album, made from the still image.
///
/// Two layers: a heavily blurred copy filling everything, drifting one way, and the sharp cover drifting and
/// zooming the other way over it, which reads as depth. Both move inside Core Animation, so it costs the app
/// nothing per frame, and both stop while the music is paused. A new cover crossfades in.
struct ArtworkView: NSViewRepresentable {
    var image: NSImage?
    var moving: Bool

    func makeNSView(context: Context) -> ArtworkLayerView { ArtworkLayerView() }

    func updateNSView(_ view: ArtworkLayerView, context: Context) {
        view.set(image: image)
        view.setMoving(moving)
    }
}

final class ArtworkLayerView: NSView {
    private let back = CALayer()
    private let front = CALayer()
    private let shade = CAGradientLayer()
    private var current: NSImage?
    private var moving = true

    private static let ci = CIContext(options: [.cacheIntermediates: false])

    override init(frame: NSRect) {
        super.init(frame: frame)
        layer = CALayer()
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        layer?.masksToBounds = true
        for l in [back, front] {
            l.contentsGravity = .resizeAspectFill
            l.masksToBounds = true
            layer?.addSublayer(l)
        }
        back.opacity = 0.9
        // darker towards the bottom, where the title and controls sit
        shade.colors = [NSColor.black.withAlphaComponent(0.25).cgColor, NSColor.clear.cgColor,
                        NSColor.black.withAlphaComponent(0.35).cgColor, NSColor.black.withAlphaComponent(0.8).cgColor]
        shade.locations = [0, 0.25, 0.6, 1]
        shade.startPoint = CGPoint(x: 0.5, y: 1)
        shade.endPoint = CGPoint(x: 0.5, y: 0)
        layer?.addSublayer(shade)
        addDrift()
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let b = bounds
        // big enough that drifting and zooming never shows an edge
        back.bounds = CGRect(x: 0, y: 0, width: b.width * 1.3, height: b.height * 1.3)
        back.position = CGPoint(x: b.midX, y: b.midY)
        front.bounds = CGRect(x: 0, y: 0, width: b.width * 1.08, height: b.height * 1.08)
        front.position = CGPoint(x: b.midX, y: b.midY)
        shade.frame = b
        CATransaction.commit()
    }

    func set(image: NSImage?) {
        guard image !== current else { return }
        current = image
        let fade = CATransition()
        fade.type = .fade
        fade.duration = 0.9
        front.add(fade, forKey: "fade")
        back.add(fade, forKey: "fade")
        let cg = image?.cgImage(forProposedRect: nil, context: nil, hints: nil)
        front.contents = cg
        back.contents = cg.flatMap(Self.blurred)
    }

    func setMoving(_ on: Bool) {
        guard on != moving, let root = layer else { return }
        moving = on
        // pause or resume every animation in place
        if on {
            let paused = root.timeOffset
            root.speed = 1
            root.timeOffset = 0
            root.beginTime = 0
            root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else {
            let t = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0
            root.timeOffset = t
        }
    }

    private func addDrift() {
        front.add(Self.drift(scale: [1.0, 1.1, 1.04, 1.12, 1.0], move: [(0, 0), (-25, 15), (20, -20), (-10, -25), (0, 0)], duration: 48), forKey: "drift")
        back.add(Self.drift(scale: [1.15, 1.05, 1.12, 1.08, 1.15], move: [(0, 0), (30, -20), (-25, 20), (20, 30), (0, 0)], duration: 64), forKey: "drift")
    }

    /// A slow loop through a few framings; `move` is in points.
    private static func drift(scale: [CGFloat], move: [(CGFloat, CGFloat)], duration: CFTimeInterval) -> CAAnimationGroup {
        let s = CAKeyframeAnimation(keyPath: "transform.scale")
        s.values = scale
        let x = CAKeyframeAnimation(keyPath: "transform.translation.x")
        x.values = move.map(\.0)
        let y = CAKeyframeAnimation(keyPath: "transform.translation.y")
        y.values = move.map(\.1)
        for a in [s, x, y] { a.calculationMode = .cubic }
        let g = CAAnimationGroup()
        g.animations = [s, x, y]
        g.duration = duration
        g.repeatCount = .infinity
        g.isRemovedOnCompletion = false
        return g
    }

    /// A small, very blurred copy: it's only ever seen as colour and light.
    private static func blurred(_ cg: CGImage) -> CGImage? {
        let small = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: 256 / CGFloat(cg.width), y: 256 / CGFloat(cg.height)))
        let out = small.clampedToExtent().applyingGaussianBlur(sigma: 18).cropped(to: small.extent)
        return ci.createCGImage(out, from: out.extent)
    }
}
