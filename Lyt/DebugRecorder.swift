import AVFoundation
import Foundation
import os

/// For testing only: with LYT_DEBUG_RECORD=<path.wav> (and optionally LYT_DEBUG_RECORD_SECONDS, default 60),
/// keeps that many seconds of the system audio Lyt already hears, as mono, and writes it to the file.
/// Off unless the variable is set.
final class DebugRecorder: Sendable {
    let url: URL
    let seconds: Double
    private let state = OSAllocatedUnfairLock(initialState: (samples: [Float](), rate: 0.0, started: Date?.none, done: false))

    static func fromEnvironment() -> DebugRecorder? {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["LYT_DEBUG_RECORD"], !path.isEmpty else { return nil }
        return DebugRecorder(url: URL(fileURLWithPath: path), seconds: Double(env["LYT_DEBUG_RECORD_SECONDS"] ?? "") ?? 60)
    }

    init(url: URL, seconds: Double) { self.url = url; self.seconds = seconds }

    /// Called on the audio thread.
    func append(_ samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double) {
        state.withLockUnchecked { s in
            guard !s.done else { return }
            if s.started == nil { s.started = Date(); s.rate = sampleRate; s.samples.reserveCapacity(Int(sampleRate * seconds)) }
            let ch = max(1, channels)
            var i = 0
            while i + ch <= samples.count {
                var sum: Float = 0
                for c in 0..<ch { sum += samples[i + c] }
                s.samples.append(sum / Float(ch))
                i += ch
            }
            if Double(s.samples.count) >= s.rate * seconds { s.done = true }
        }
    }

    /// When the recording started, once it's complete; nil while still recording.
    var finishedStart: Date? { state.withLock { $0.done ? $0.started : nil } }

    func write() throws {
        let (samples, rate) = state.withLock { ($0.samples, $0.rate) }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false)!
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count))!
        buffer.frameLength = AVAudioFrameCount(samples.count)
        samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: samples.count) }
        let file = try AVAudioFile(forWriting: url, settings: format.settings, commonFormat: .pcmFormatFloat32, interleaved: false)
        try file.write(from: buffer)
    }
}
