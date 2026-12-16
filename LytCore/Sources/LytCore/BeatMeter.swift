import Foundation

/// How hard the bass is hitting right now, 0...1, from raw audio samples.
///
/// The sound is low-passed (two stacked 150 Hz filters: kick and bass), measured in short windows, and
/// normalised against a slowly moving floor and peak, so quiet and loud songs both use the whole range.
/// It rises fast and falls slowly, so the light snaps on a kick and fades between them.
/// Same idea and constants as the original backlit web app's (MIT, see NOTICE.md) `Meter` (lib/client.ts).
public struct BeatMeter: Sendable {
    public private(set) var level: Double = 0
    /// Consecutive windows of exact digital silence. A tap the person hasn't allowed delivers only zeros.
    public private(set) var silentWindows = 0

    private var sampleRate: Double = 0
    private var lp1 = Biquad(), lp2 = Biquad()
    private var sum = 0.0, count = 0, nonZero = false
    private var floor = 0.15, peak = 0.5

    public init() {}

    /// Samples interleaved by channel, as an audio callback hands them over.
    public mutating func process(_ samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate rate: Double) {
        guard channels > 0, rate > 0 else { return }
        if rate != sampleRate {
            sampleRate = rate
            lp1 = Biquad.lowPass(cutoff: 150, sampleRate: rate)
            lp2 = lp1
        }
        let window = Int(rate / 47) // ~21 ms
        var i = 0
        while i + channels <= samples.count {
            var mono: Float = 0
            for c in 0..<channels { mono += samples[i + c] }
            if mono != 0 { nonZero = true }
            let y = lp2.run(lp1.run(Double(mono) / Double(channels)))
            sum += y * y
            count += 1
            if count >= window { finishWindow() }
            i += channels
        }
    }

    private mutating func finishWindow() {
        let rms = (sum / Double(count)).squareRoot()
        silentWindows = nonZero ? 0 : silentWindows + 1
        sum = 0; count = 0; nonZero = false

        let x = min(1, rms * 4)
        floor = min(floor * 0.995 + x * 0.005, x + 0.02)
        peak = max(peak * 0.997, x, floor + 0.08)
        let n = max(0, min(1, (x - floor) / (peak - floor)))
        level += (n - level) * (n > level ? 0.55 : 0.09)
    }
}

/// A second-order filter (RBJ cookbook form).
struct Biquad: Sendable {
    var b0 = 1.0, b1 = 0.0, b2 = 0.0, a1 = 0.0, a2 = 0.0
    var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0

    static func lowPass(cutoff: Double, sampleRate: Double, q: Double = 0.707) -> Biquad {
        let w = 2 * Double.pi * cutoff / sampleRate, cw = cos(w), alpha = sin(w) / (2 * q), a0 = 1 + alpha
        var f = Biquad()
        f.b0 = (1 - cw) / 2 / a0; f.b1 = (1 - cw) / a0; f.b2 = f.b0
        f.a1 = -2 * cw / a0; f.a2 = (1 - alpha) / a0
        return f
    }

    mutating func run(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}
