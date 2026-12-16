import LytCore
import SwiftUI

// Reactions in the Thread style: an Apple emoji right after the word that calls for it ("break my heart 💔"), the
// way people put emoji in a text. It arrives with its word, plays once (a beat, a shake, a twinkle…) on the line
// being sung, then stays in the text. The motion is one number, `t` (0 → 1), that SwiftUI animates once; between
// reactions nothing runs.

extension ReactionKind {
    /// Seconds the emoji's little moment lasts.
    var duration: Double {
        switch self {
        case .bounce: 1.0
        case .heartbeat: 1.1
        default: 1.2
        }
    }
}

/// The emoji after a word.
struct InlineReaction: View {
    let kind: ReactionKind
    /// The text size of the words around it.
    let size: CGFloat
    /// Its word is on screen.
    let shown: Bool
    /// On the line being sung, live: plays when its word arrives. Browsing or older lines just show it.
    let live: Bool
    /// Renders only: a fixed moment of the motion.
    var frame: Double? = nil

    @State private var t = 1.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        Text(kind.emoji)
            .font(.system(size: size * 0.92))
            .modifier(ReactionMotion(kind: kind, t: still ? 1 : frame ?? t, unit: size))
            .opacity(shown ? 1 : 0)
            .animation(.easeOut(duration: 0.18), value: shown)
            .onAppear { if shown, live { play() } }
            .onChange(of: shown) { if shown, live { play() } }
            .accessibilityHidden(true)
    }

    private func play() {
        var tx = Transaction()
        tx.disablesAnimations = true
        withTransaction(tx) { t = 0 }
        DispatchQueue.main.async { withAnimation(.linear(duration: kind.duration)) { t = 1 } }
    }
}

/// Each emoji's moment, from `t`: it pops in, then does its own thing, and is back at rest at t = 1.
struct ReactionMotion: ViewModifier, Animatable {
    let kind: ReactionKind
    var t: Double
    /// The emoji's size; offsets scale with it.
    let unit: CGFloat

    nonisolated var animatableData: Double {
        get { t }
        set { t = newValue }
    }

    func body(content: Content) -> some View {
        let m = motion
        content
            .scaleEffect(x: m.sx, y: m.sy, anchor: m.anchor)
            .rotationEffect(.degrees(m.degrees), anchor: m.anchor)
            .offset(x: m.dx, y: m.dy)
    }

    private struct Pose { var sx = 1.0, sy = 1.0, degrees = 0.0, dx = 0.0, dy = 0.0, anchor = UnitPoint.center }

    private var motion: Pose {
        guard t > 0, t < 1 else { return Pose() }
        let pop = back(seg(t, 0, 0.25))
        var p = Pose(sx: pop, sy: pop)
        let u = Double(unit)
        switch kind {
        case .heartbeat:
            let beat = 1 + 0.3 * bump(seg(t, 0.3, 0.45)) + 0.22 * bump(seg(t, 0.5, 0.65))
            p.sx *= beat; p.sy *= beat
        case .heartbreak:
            let shaking = bump(seg(t, 0.28, 0.75))
            p.degrees = sin(t * 70) * 14 * shaking
            p.dy = 0.18 * u * bump(seg(t, 0.55, 0.95))
        case .hearts:
            let rise = bump(seg(t, 0.25, 0.95))
            p.dy = -0.4 * u * rise
            p.degrees = sin(t * 14) * 10 * rise
        case .tear:
            p.degrees = -10 * bump(seg(t, 0.25, 0.9))
            p.dy = 0.15 * u * bump(seg(t, 0.35, 0.95))
        case .flame:
            p.anchor = .bottom
            let f = bump(seg(t, 0.2, 1))
            p.sy *= 1 + 0.16 * sin(t * 42) * f
            p.sx *= 1 - 0.06 * sin(t * 33 + 1) * f
            p.degrees = 5 * sin(t * 25) * f
        case .rain:
            p.dy = 0.12 * u * sin(t * .pi * 5) * (1 - t)
        case .sparkle:
            let tw = 1 + 0.35 * bump(seg(t, 0.35, 0.65))
            p.sx *= tw; p.sy *= tw
            p.degrees = 90 * easeOut(seg(t, 0.15, 0.9))
        case .kiss:
            let pucker = bump(seg(t, 0.35, 0.55))
            p.sx *= 1 - 0.25 * pucker; p.sy *= 1 + 0.15 * pucker
            p.degrees = -14 * bump(seg(t, 0.3, 0.95))
        case .phone:
            p.degrees = sin(t * .pi * 2 * 8) * 18 * bump(seg(t, 0.2, 0.9))
        case .bounce:
            p.anchor = .bottom
            let hop: Double
            if t < 0.55 { let v = t / 0.55; hop = 4 * v * (1 - v) } else { let v = (t - 0.55) / 0.45; hop = 0.5 * 4 * v * (1 - v) }
            p.dy = -0.5 * u * hop
            p.degrees = 10 * sin(t * .pi * 4)
        }
        return p
    }
}

private func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { min(1, max(0, (t - a) / (b - a))) }
private func easeOut(_ x: Double) -> Double { 1 - pow(1 - x, 3) }
/// Overshoots a little, then settles at 1.
private func back(_ x: Double) -> Double {
    let c = 2.0, y = x - 1
    return 1 + (c + 1) * y * y * y + c * y * y
}
private func bump(_ x: Double) -> Double { x <= 0 || x >= 1 ? 0 : sin(.pi * x) }
