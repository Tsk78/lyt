import AudioToolbox
import CoreAudio
import Foundation
import Observation

/// The volume of the Mac's current sound output (AirPods, speakers, a display…), for the lock-screen card.
/// Follows the default output as it changes, and the volume as the keyboard keys or Control Center move it.
/// Made on lock and stopped on unlock, so its listeners only exist while the card does.
@MainActor @Observable
final class OutputVolume {
    /// The output's name, e.g. "AirPods Pro"; empty when there is none.
    private(set) var name = ""
    /// 0…1.
    private(set) var level: Float = 0
    /// False when the output has no volume we can set (some digital outputs): the card hides the slider then.
    private(set) var settable = false

    @ObservationIgnored private var device = AudioObjectID(kAudioObjectUnknown)
    @ObservationIgnored private var listener: AudioObjectPropertyListenerBlock?
    @ObservationIgnored private var watched: [(AudioObjectID, AudioObjectPropertyAddress)] = []

    func start() {
        guard listener == nil else { return }
        let block: AudioObjectPropertyListenerBlock = { [weak self] _, _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
        listener = block
        var def = Self.defaultOutputAddress
        if AudioObjectAddPropertyListenerBlock(AudioObjectID(kAudioObjectSystemObject), &def, .main, block) == noErr {
            watched.append((AudioObjectID(kAudioObjectSystemObject), def))
        }
        refresh()
    }

    func stop() {
        guard let listener else { return }
        for (id, address) in watched {
            var a = address
            AudioObjectRemovePropertyListenerBlock(id, &a, .main, listener)
        }
        watched = []
        self.listener = nil
    }

    /// Sets the output's volume, keeping its left/right balance.
    func set(_ value: Float) {
        let v = min(1, max(0, value))
        level = v
        guard device != kAudioObjectUnknown else { return }
        var main = Self.virtualMain
        var f = Float32(v)
        if Self.serviceSettable(device, main),
           AudioHardwareServiceSetPropertyData(device, &main, 0, nil, UInt32(MemoryLayout<Float32>.size), &f) == noErr { return }
        for element in Self.elements(device) {
            var a = Self.scalar(element)
            _ = AudioObjectSetPropertyData(device, &a, 0, nil, UInt32(MemoryLayout<Float32>.size), &f)
        }
    }

    private func refresh() {
        let now = Self.defaultOutput()
        if now != device { watch(now) }
        name = now == kAudioObjectUnknown ? "" : Self.name(of: now)
        var main = Self.virtualMain
        var f = Float32(0)
        var size = UInt32(MemoryLayout<Float32>.size)
        if now != kAudioObjectUnknown, AudioHardwareServiceHasProperty(now, &main),
           AudioHardwareServiceGetPropertyData(now, &main, 0, nil, &size, &f) == noErr {
            level = f
            settable = Self.serviceSettable(now, main)
        } else if let first = Self.elements(now).first {
            var a = Self.scalar(first)
            size = UInt32(MemoryLayout<Float32>.size)
            level = AudioObjectGetPropertyData(now, &a, 0, nil, &size, &f) == noErr ? f : 0
            settable = true
        } else {
            settable = false
        }
    }

    /// Moves the volume listeners to a new output device.
    private func watch(_ new: AudioObjectID) {
        guard let listener else { return }
        // keep the default-device listener (the first), drop the old device's
        for (id, address) in watched.dropFirst() {
            var a = address
            AudioObjectRemovePropertyListenerBlock(id, &a, .main, listener)
        }
        watched = Array(watched.prefix(1))
        device = new
        guard new != kAudioObjectUnknown else { return }
        // the volume keys change the per-channel or main scalar; the virtual main follows them
        for element in [kAudioObjectPropertyElementMain, 1, 2] {
            var a = Self.scalar(element)
            if AudioObjectHasProperty(new, &a), AudioObjectAddPropertyListenerBlock(new, &a, .main, listener) == noErr {
                watched.append((new, a))
            }
        }
    }

    // MARK: Core Audio

    private static let defaultOutputAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)

    private static let virtualMain = AudioObjectPropertyAddress(
        mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)

    private static func scalar(_ element: AudioObjectPropertyElement) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyVolumeScalar,
                                   mScope: kAudioDevicePropertyScopeOutput, mElement: element)
    }

    private static func defaultOutput() -> AudioObjectID {
        var a = defaultOutputAddress
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &a, 0, nil, &size, &id) == noErr else {
            return AudioObjectID(kAudioObjectUnknown)
        }
        return id
    }

    /// The elements whose scalar volume can be set: the main one, else the left and right channels.
    private static func elements(_ id: AudioObjectID) -> [AudioObjectPropertyElement] {
        guard id != kAudioObjectUnknown else { return [] }
        func settable(_ e: AudioObjectPropertyElement) -> Bool {
            var a = scalar(e)
            var ok: DarwinBoolean = false
            return AudioObjectHasProperty(id, &a) && AudioObjectIsPropertySettable(id, &a, &ok) == noErr && ok.boolValue
        }
        if settable(kAudioObjectPropertyElementMain) { return [kAudioObjectPropertyElementMain] }
        return [1, 2].filter(settable)
    }

    private static func serviceSettable(_ id: AudioObjectID, _ address: AudioObjectPropertyAddress) -> Bool {
        var a = address
        var ok: DarwinBoolean = false
        return AudioHardwareServiceHasProperty(id, &a) && AudioHardwareServiceIsPropertySettable(id, &a, &ok) == noErr && ok.boolValue
    }

    private static func name(of id: AudioObjectID) -> String {
        var a = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                           mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var name: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(id, &a, 0, nil, &size, &name) == noErr, let name else { return "" }
        return name.takeRetainedValue() as String
    }
}
