import Foundation
import Testing
@testable import LytCore

private let rate = 48_000.0

/// Stereo samples of a sine at `freq` Hz, `seconds` long.
private func tone(_ freq: Double, seconds: Double, amp: Float = 0.5, phase: inout Double) -> [Float] {
    let n = Int(seconds * rate)
    var out = [Float](repeating: 0, count: n * 2)
    for i in 0..<n {
        let v = amp * Float(sin(phase)); phase += 2 * .pi * freq / rate
        out[2 * i] = v; out[2 * i + 1] = v
    }
    return out
}

/// Feed in 10 ms blocks (like an audio callback) and record the level after each block.
private func feed(_ m: inout BeatMeter, _ s: [Float]) -> [Double] {
    var levels: [Double] = []
    let block = 960 // 480 frames × 2 channels
    var i = 0
    while i < s.count {
        let end = min(s.count, i + block)
        s[i..<end].withUnsafeBufferPointer { m.process($0, channels: 2, sampleRate: rate) }
        levels.append(m.level)
        i = end
    }
    return levels
}

@Test func kicksLightItUpAndGapsLetItFall() {
    var m = BeatMeter(), phase = 0.0
    var on: [Double] = [], off: [Double] = []
    for _ in 0..<8 { // a 60 Hz "kick" every half second
        on = feed(&m, tone(60, seconds: 0.25, phase: &phase))
        off = feed(&m, [Float](repeating: 0, count: Int(0.25 * rate) * 2))
    }
    #expect(on.max()! > 0.6)
    #expect(off.last! < on.max()! * 0.4) // it fades between kicks rather than dropping dead
}

@Test func trebleBarelyMovesIt() {
    var m = BeatMeter(), phase = 0.0
    var levels: [Double] = []
    for _ in 0..<8 {
        levels += feed(&m, tone(5000, seconds: 0.25, phase: &phase))
        levels += feed(&m, [Float](repeating: 0, count: Int(0.25 * rate) * 2))
    }
    #expect(levels.suffix(100).max()! < 0.2)
}

@Test func notesDigitalSilence() {
    var m = BeatMeter()
    _ = feed(&m, [Float](repeating: 0, count: Int(rate) * 2))
    #expect(m.silentWindows > 40)
    var phase = 0.0
    _ = feed(&m, tone(80, seconds: 0.1, phase: &phase))
    #expect(m.silentWindows == 0)
}
