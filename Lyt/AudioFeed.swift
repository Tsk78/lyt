import Foundation
import os

/// Hands the tapped system audio, as mono, from the audio thread to whoever is listening for words
/// (`TimingLearner`). Off unless switched on; holds at most a few seconds, then drops the oldest.
final class AudioFeed: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (on: false, samples: [Float](), rate: 48000.0))
    private static let maxSeconds = 8.0

    var isOn: Bool {
        get { state.withLock { $0.on } }
        set { state.withLock { $0.on = newValue; if !newValue { $0.samples.removeAll(keepingCapacity: true) } } }
    }

    /// Called on the audio thread.
    func append(_ samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double) {
        state.withLockUnchecked { s in
            guard s.on else { return }
            s.rate = sampleRate
            let ch = max(1, channels)
            var i = 0
            while i + ch <= samples.count {
                var sum: Float = 0
                for c in 0..<ch { sum += samples[i + c] }
                s.samples.append(sum / Float(ch))
                i += ch
            }
            let cap = Int(sampleRate * Self.maxSeconds)
            if s.samples.count > cap { s.samples.removeFirst(s.samples.count - cap) }
        }
    }

    /// Everything gathered since the last call.
    func drain() -> (samples: [Float], rate: Double) {
        state.withLock { s in
            defer { s.samples.removeAll(keepingCapacity: true) }
            return (s.samples, s.rate)
        }
    }
}
