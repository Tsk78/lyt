import AudioToolbox
import LytCore
import CoreAudio
import Foundation
import Observation
import os

/// Listens to what the Mac is playing (all apps, through a Core Audio process tap): to measure the bass for the
/// glow, and, when a song only has plain lyrics, to let on-device speech recognition time them (`TimingLearner`).
/// Nothing is recorded, kept or sent anywhere: samples go through `BeatMeter` and `AudioFeed` and are dropped.
///
/// The tap is a private aggregate device on top of the current output, so the sound itself is untouched.
/// It's rebuilt when the output changes (headphones, AirPods, a display's speakers).
@MainActor
@Observable
final class AudioTap {
    enum Hearing: Equatable {
        case off          // not listening
        case listening    // samples are coming in
        case silent       // only zeros: most likely the person hasn't allowed audio capture
        case unavailable  // this Mac can't do it (macOS before 14.2) or Core Audio said no
    }

    private(set) var hearing: Hearing = .off
    private static let log = Logger(subsystem: "io.github.tsk78.lyt", category: "beat")

    /// Read from any thread (the glow's display link).
    nonisolated let meter = SharedMeter()
    /// Samples for speech recognition, while `TimingLearner` has it switched on.
    nonisolated let feed = AudioFeed()
    /// Testing only (LYT_DEBUG_RECORD): keeps a minute of what the tap hears.
    nonisolated let recorder = DebugRecorder.fromEnvironment()

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggregateID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private var watchdog: Timer?
    private let ioQueue = DispatchQueue(label: "lyt.audiotap", qos: .userInteractive)
    private var outputListener: AudioObjectPropertyListenerBlock?

    var isRunning: Bool { procID != nil }

    /// Who needs the tap. It runs while anyone does.
    enum Reason: Hashable { case glow, lyrics, vinyl }
    @ObservationIgnored private var wanted: Set<Reason> = []

    func want(_ reason: Reason, _ on: Bool) {
        // only touch the set when it really changes: any write wakes everything that watches it
        guard wanted.contains(reason) != on else { return }
        if on { wanted.insert(reason) } else { wanted.remove(reason) }
        if wanted.isEmpty { stop() } else { start() }
    }

    func start() {
        guard !isRunning else { return }
        guard #available(macOS 14.2, *) else { hearing = .unavailable; return }
        do {
            try build()
            hearing = .listening
            watchOutput()
            // A tap that isn't allowed still runs, but hands over silence. Give it a few seconds of music to show up.
            watchdog = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self, self.isRunning else { return }
                    self.hearing = self.meter.silentWindows > 47 * 4 ? .silent : .listening
                    Self.log.debug("beat \(String(describing: self.hearing), privacy: .public) peak \(self.meter.takePeak(), format: .fixed(precision: 2), privacy: .public) silentWindows \(self.meter.silentWindows, privacy: .public)")
                }
            }
        } catch {
            Self.log.error("audio tap failed: \(String(describing: error), privacy: .public)")
            teardown()
            hearing = .unavailable
        }
    }

    func stop() {
        guard isRunning || hearing != .off else { return }
        teardown()
        unwatchOutput()
        hearing = .off
    }

    // MARK: - Core Audio

    struct CAError: Error { let what: String; let status: OSStatus }

    @available(macOS 14.2, *)
    private func build() throws {
        // 1. a tap on everything the Mac plays, private to us, leaving the sound as it is
        let desc = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var tap = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateProcessTap(desc, &tap), "create tap")
        tapID = tap

        // 2. an aggregate device made of the current output plus the tap
        let outputUID = try Self.defaultOutputUID()
        let config: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Lyt listener",
            kAudioAggregateDeviceUIDKey: "io.github.tsk78.lyt.tap.\(UUID().uuidString)",
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        var agg = AudioObjectID(kAudioObjectUnknown)
        try check(AudioHardwareCreateAggregateDevice(config as CFDictionary, &agg), "create aggregate device")
        aggregateID = agg

        // 3. the tap's format: we only read 32-bit float samples
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        try check(AudioObjectGetPropertyData(tap, &addr, 0, nil, &size, &format), "read tap format")
        guard format.mFormatID == kAudioFormatLinearPCM, format.mFormatFlags & kAudioFormatFlagIsFloat != 0, format.mBitsPerChannel == 32 else {
            throw CAError(what: "unexpected tap format", status: 0)
        }
        let rate = format.mSampleRate
        let interleaved = format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0

        // 4. read the samples as they come, measure, drop
        var proc: AudioDeviceIOProcID?
        try check(AudioDeviceCreateIOProcIDWithBlock(&proc, agg, ioQueue, Self.ioBlock(meter: meter, feed: feed, recorder: recorder, interleaved: interleaved, rate: rate)), "create IO proc")
        procID = proc
        try check(AudioDeviceStart(agg, proc), "start")
    }

    /// Built outside the main actor: Core Audio calls it on its own real-time thread, and a closure written
    /// inside a main-actor method would assert it's on the main thread and crash.
    private nonisolated static func ioBlock(meter: SharedMeter, feed: AudioFeed, recorder: DebugRecorder?, interleaved: Bool, rate: Double) -> AudioDeviceIOBlock {
        { _, input, _, _, _ in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: input))
            for buffer in buffers {
                guard let data = buffer.mData else { continue }
                let n = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
                let samples = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: n)
                meter.process(samples, channels: interleaved ? Int(buffer.mNumberChannels) : 1, sampleRate: rate)
                recorder?.append(samples, channels: interleaved ? Int(buffer.mNumberChannels) : 1, sampleRate: rate)
                feed.append(samples, channels: interleaved ? Int(buffer.mNumberChannels) : 1, sampleRate: rate)
                if !interleaved { break } // one channel is enough for the bass
            }
        }
    }

    private func teardown() {
        watchdog?.invalidate(); watchdog = nil
        if let procID {
            AudioDeviceStop(aggregateID, procID)
            AudioDeviceDestroyIOProcID(aggregateID, procID)
        }
        procID = nil
        if aggregateID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggregateID) }
        aggregateID = AudioObjectID(kAudioObjectUnknown)
        if tapID != kAudioObjectUnknown, #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
        tapID = AudioObjectID(kAudioObjectUnknown)
        meter.reset()
    }

    private func check(_ status: OSStatus, _ what: String) throws {
        if status != noErr { throw CAError(what: what, status: status) }
    }

    private static func defaultOutputUID() throws -> String {
        var device = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        let s1 = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device)
        guard s1 == noErr else { throw CAError(what: "default output", status: s1) }

        var uid: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        addr.mSelector = kAudioDevicePropertyDeviceUID
        let s2 = AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &uid)
        guard s2 == noErr, let uid else { throw CAError(what: "output UID", status: s2) }
        return uid.takeRetainedValue() as String
    }

    // MARK: - output changes

    private static var outputAddress = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private func watchOutput() {
        guard outputListener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            Task { @MainActor in
                guard let self, self.isRunning else { return }
                self.teardown()
                self.start()
            }
        }
        outputListener = block
        AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.outputAddress, DispatchQueue.main, block)
    }

    private func unwatchOutput() {
        guard let block = outputListener else { return }
        AudioObjectRemovePropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &Self.outputAddress, DispatchQueue.main, block)
        outputListener = nil
    }
}

/// A `BeatMeter` behind a lock: the audio thread writes, the display link reads.
final class SharedMeter: Sendable {
    private let state = OSAllocatedUnfairLock(initialState: (meter: BeatMeter(), peak: 0.0))

    func process(_ samples: UnsafeBufferPointer<Float>, channels: Int, sampleRate: Double) {
        state.withLockUnchecked {
            $0.meter.process(samples, channels: channels, sampleRate: sampleRate)
            $0.peak = max($0.peak, $0.meter.level)
        }
    }

    /// The highest level since the last call (for the log).
    func takePeak() -> Double { state.withLock { s in defer { s.peak = 0 }; return s.peak } }

    var level: Double { state.withLock { $0.meter.level } }
    var silentWindows: Int { state.withLock { $0.meter.silentWindows } }
    func reset() { state.withLock { $0 = (BeatMeter(), 0) } }
}
