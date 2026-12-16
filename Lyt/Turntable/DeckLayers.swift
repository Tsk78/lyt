import AppKit
import SwiftUI

/// The deck's still parts drawn once to pictures: the plinth and platter, the light on the record, the arm, its base.
struct DeckArt {
    let key: Int
    let base: CGImage, sheen: CGImage, arm: CGImage, pivot: CGImage
    let g: DeckGeometry

    @MainActor
    init?(g: DeckGeometry) {
        func draw(_ v: some View) -> CGImage? {
            let r = ImageRenderer(content: v.frame(width: g.side, height: g.side))
            r.scale = 2
            return r.cgImage
        }
        let r = g.recordR
        let sheen = Circle()
            .fill(AngularGradient(colors: [.white.opacity(0), .white.opacity(0.13), .white.opacity(0), .white.opacity(0),
                                           .white.opacity(0.1), .white.opacity(0), .white.opacity(0)],
                                  center: .center, angle: .degrees(-35)))
            .overlay(Circle().fill(Color(white: 0.75)).frame(width: r * 0.035, height: r * 0.035))
            .frame(width: r * 2, height: r * 2)
            .position(g.center)
        guard let base = draw(DeckBase(g: g)), let sh = draw(sheen), let arm = draw(ArmView(g: g)), let pivot = draw(PivotView(g: g))
        else { return nil }
        self.key = Int(g.side); self.g = g
        self.base = base; self.sheen = sh; self.arm = arm; self.pivot = pivot
    }
}

/// The deck as Core Animation layers: the record turns and the arm swings on the GPU, so a playing deck costs little.
struct DeckLayers: NSViewRepresentable {
    let art: DeckArt?
    let record: CGImage?
    let spinning: Bool
    let period: Double
    /// Degrees clockwise from rest.
    let arm: Double
    let dragging: Bool
    let visible: Bool

    func makeNSView(context: Context) -> DeckLayerView { DeckLayerView() }

    func updateNSView(_ v: DeckLayerView, context: Context) {
        v.update(art: art, record: record)
        v.swing(to: arm, dragging: dragging)
        v.spin(spinning, period: period)
        v.setVisible(visible)
    }
}

final class DeckLayerView: NSView {
    private let root = CALayer()
    private let base = CALayer(), disc = CALayer(), sheen = CALayer(), arm = CALayer(), pivot = CALayer()
    private var artKey: Int?
    private var recordImage: CGImage?
    private var spinning = false
    private var period = 1.8
    private var armAngle = 0.0

    init() {
        super.init(frame: .zero)
        layer = root
        wantsLayer = true
        for l in [base, disc, sheen, arm, pivot] { root.addSublayer(l); l.contentsGravity = .resize }
        // the record's image is already round; the arm's picture fills the deck and turns about the pivot
        disc.shadowOpacity = 0
    }
    required init?(coder: NSCoder) { fatalError() }

    /// Clicks go to SwiftUI's gesture, not to the layers.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func update(art: DeckArt?, record: CGImage?) {
        CATransaction.begin(); CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if let art, art.key != artKey {
            artKey = art.key
            let g = art.g, s = g.side
            root.frame = CGRect(x: 0, y: 0, width: s, height: s)
            // layers here are y-up: flip SwiftUI's top-left points
            for (l, img) in [(base, art.base), (sheen, art.sheen), (pivot, art.pivot)] {
                l.frame = root.bounds; l.contents = img
            }
            let r = g.recordR
            disc.bounds = CGRect(x: 0, y: 0, width: r * 2, height: r * 2)
            disc.position = CGPoint(x: g.center.x, y: s - g.center.y)
            arm.bounds = root.bounds
            arm.contents = art.arm
            arm.anchorPoint = CGPoint(x: g.pivot.x / s, y: 1 - g.pivot.y / s)
            arm.position = CGPoint(x: g.pivot.x, y: s - g.pivot.y)
            arm.shadowOpacity = 0
            arm.setAffineTransform(CGAffineTransform(rotationAngle: -armAngle * .pi / 180))
        }
        if let record, record !== recordImage {
            recordImage = record
            disc.contents = record
        }
    }

    /// Dragging follows the pointer; moving along the song glides; play and pause swing over.
    func swing(to deg: Double, dragging: Bool) {
        guard deg != armAngle else { return }
        let jump = abs(deg - armAngle)
        armAngle = deg
        CATransaction.begin()
        if dragging { CATransaction.setDisableActions(true) }
        else if jump < 1.5 {
            CATransaction.setAnimationDuration(1); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .linear))
        } else {
            CATransaction.setAnimationDuration(0.6); CATransaction.setAnimationTimingFunction(CAMediaTimingFunction(name: .easeInEaseOut))
        }
        arm.setAffineTransform(CGAffineTransform(rotationAngle: -deg * .pi / 180))
        CATransaction.commit()
    }

    /// Eases up to speed, turns steadily, and coasts to a stop (as the desktop vinyl does).
    func spin(_ on: Bool, period: Double) {
        let changed = period != self.period
        self.period = period
        guard on != spinning || (on && changed) else { return }
        spinning = on
        let angle = (disc.presentation()?.value(forKeyPath: "transform.rotation.z") as? CGFloat) ?? 0
        disc.removeAllAnimations()
        CATransaction.begin(); CATransaction.setDisableActions(true)
        let speed = -2 * .pi / period
        let rate = CAFrameRateRange(minimum: 30, maximum: 60, preferred: 60)
        if on {
            let up = 0.6, upTurn = speed * up / 2
            disc.setValue(angle + upTurn, forKeyPath: "transform.rotation.z")
            let ease = CABasicAnimation(keyPath: "transform.rotation.z")
            ease.fromValue = angle; ease.toValue = angle + upTurn; ease.duration = up
            ease.timingFunction = CAMediaTimingFunction(name: .easeIn); ease.preferredFrameRateRange = rate
            disc.add(ease, forKey: "up")
            let loop = CABasicAnimation(keyPath: "transform.rotation.z")
            loop.fromValue = angle + upTurn; loop.toValue = angle + upTurn - 2 * .pi
            loop.duration = period; loop.repeatCount = .infinity
            loop.beginTime = disc.convertTime(CACurrentMediaTime(), from: nil) + up
            loop.fillMode = .forwards; loop.preferredFrameRateRange = rate
            disc.add(loop, forKey: "spin")
        } else {
            let down = 1.2, downTurn = speed * down / 2
            disc.setValue(angle + downTurn, forKeyPath: "transform.rotation.z")
            let ease = CABasicAnimation(keyPath: "transform.rotation.z")
            ease.fromValue = angle; ease.toValue = angle + downTurn; ease.duration = down
            ease.timingFunction = CAMediaTimingFunction(name: .easeOut); ease.preferredFrameRateRange = rate
            disc.add(ease, forKey: "down")
        }
        CATransaction.commit()
    }

    /// Hidden behind other windows: stop the layers' clock; shown again: carry on where it stopped.
    func setVisible(_ visible: Bool) {
        if visible, root.speed == 0 {
            let paused = root.timeOffset
            root.speed = 1; root.timeOffset = 0; root.beginTime = 0
            root.beginTime = root.convertTime(CACurrentMediaTime(), from: nil) - paused
        } else if !visible, root.speed != 0 {
            let t = root.convertTime(CACurrentMediaTime(), from: nil)
            root.speed = 0; root.timeOffset = t
        }
    }
}
