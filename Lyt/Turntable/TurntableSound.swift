import AVFoundation

/// The turntable's sounds, made in code (no recordings): surface crackle while the record plays,
/// a soft thump as the needle lands, a tick as it lifts. Each is worked out once and then only played back,
/// and the engine only runs while there's something to play.
@MainActor
final class TurntableSound {
    private var engine: AVAudioEngine?
    private let loop = AVAudioPlayerNode()
    private let fx = AVAudioPlayerNode()
    private var sounds: Sounds?
    private var crackleOn = false
    private var stopTimer: Timer?

    private struct Sounds { let crackle, drop, lift: AVAudioPCMBuffer }

    /// Crackle on or off, at this volume (0…1).
    func crackle(_ on: Bool, volume: Double) {
        loop.volume = Float(volume)
        guard on != crackleOn else { return }
        crackleOn = on
        if on {
            guard let s = start() else { return }
            loop.scheduleBuffer(s.crackle, at: nil, options: [.loops])
            loop.play()
        } else {
            loop.stop()
            stopSoon()
        }
    }

    func drop() { play(\.drop) }
    func lift() { play(\.lift) }

    private func play(_ which: KeyPath<Sounds, AVAudioPCMBuffer>) {
        guard let s = start() else { return }
        fx.scheduleBuffer(s[keyPath: which], at: nil, options: [.interrupts])
        fx.play()
        stopSoon()
    }

    private func start() -> Sounds? {
        stopTimer?.invalidate(); stopTimer = nil
        if let engine, engine.isRunning, let sounds { return sounds }
        let e = engine ?? AVAudioEngine()
        if engine == nil {
            let rate = e.outputNode.outputFormat(forBus: 0).sampleRate
            guard rate > 0, let format = AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1) else { return nil }
            sounds = Self.make(format: format)
            e.attach(loop); e.attach(fx)
            e.connect(loop, to: e.mainMixerNode, format: format)
            e.connect(fx, to: e.mainMixerNode, format: format)
            engine = e
        }
        do { try e.start() } catch { return nil }
        return sounds
    }

    /// Stops the engine once nothing is left to play (one-shots last well under 2 s).
    private func stopSoon() {
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.crackleOn else { return }
                self.fx.stop()
                self.engine?.pause()
            }
        }
    }

    // MARK: - making the sounds

    private static func make(format: AVAudioFormat) -> Sounds? {
        let sr = Float(format.sampleRate)
        var seed: UInt32 = 0x9E37_79B9
        func noise() -> Float {
            seed ^= seed << 13; seed ^= seed >> 17; seed ^= seed << 5
            return Float(seed) / Float(UInt32.max) * 2 - 1
        }
        func buffer(_ seconds: Float, _ fill: (Int, Float) -> Float) -> AVAudioPCMBuffer? {
            let n = AVAudioFrameCount(seconds * sr)
            guard let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n), let d = b.floatChannelData?[0] else { return nil }
            b.frameLength = n
            for i in 0..<Int(n) { d[i] = max(-1, min(1, fill(i, Float(i) / sr))) }
            return b
        }
        // 12 s of surface: soft filtered hiss, a low rumble, sparse clicks of random size and the odd pop
        var hiss: Float = 0, rumble: Float = 0, click: Float = 0
        let clickChance = 9 / sr, popChance = 0.6 / sr
        let length: Float = 12
        let fade = Int(0.05 * sr), total = Int(length * sr)
        guard let crackle = buffer(length, { i, _ in
            hiss += (noise() - hiss) * 0.12
            rumble += (noise() - rumble) * 0.004
            let r = (noise() + 1) / 2
            if r < clickChance { click = 0.05 + pow((noise() + 1) / 2, 3) * 0.35 }
            else if r < clickChance + popChance { click = 0.5 + (noise() + 1) / 4 }
            let s = hiss * 0.02 + rumble * 0.25 + click * noise()
            click *= 0.86
            // soften the ends so the loop doesn't click where it joins
            let edge = min(i, total - 1 - i)
            return edge < fade ? s * Float(edge) / Float(fade) : s
        }) else { return nil }
        guard let drop = buffer(0.5, { _, t in
            sin(2 * .pi * 52 * t) * exp(-t / 0.07) * 0.55 + noise() * exp(-t / 0.012) * 0.3
        }), let lift = buffer(0.25, { _, t in
            sin(2 * .pi * 95 * t) * exp(-t / 0.03) * 0.2 + noise() * exp(-t / 0.006) * 0.18
        }) else { return nil }
        return Sounds(crackle: crackle, drop: drop, lift: lift)
    }
}
