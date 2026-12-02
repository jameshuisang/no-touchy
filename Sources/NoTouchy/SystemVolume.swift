import CoreAudio

/// Reads and sets the volume of the default output device.
enum SystemVolume {
    struct State {
        var volume: Float32
        var muted: Bool
    }

    private static let virtualMainVolume: AudioObjectPropertySelector = 0x766D_7663 // 'vmvc'

    static func current() -> State? {
        guard let device = defaultOutputDevice(),
              let volume: Float32 = get(device, virtualMainVolume) else { return nil }
        let muted: UInt32 = get(device, kAudioDevicePropertyMute) ?? 0
        return State(volume: volume, muted: muted != 0)
    }

    /// Returns false when the output device has no software volume (some HDMI displays).
    @discardableResult
    static func apply(_ state: State) -> Bool {
        guard let device = defaultOutputDevice() else { return false }
        let ok = set(device, virtualMainVolume, min(1, max(0, state.volume)))
        set(device, kAudioDevicePropertyMute, UInt32(state.muted ? 1 : 0))
        return ok
    }

    private static func defaultOutputDevice() -> AudioDeviceID? {
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                 mScope: kAudioObjectPropertyScopeGlobal,
                                                 mElement: kAudioObjectPropertyElementMain)
        let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                                &address, 0, nil, &size, &device)
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    private static func address(_ selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector,
                                   mScope: kAudioDevicePropertyScopeOutput,
                                   mElement: kAudioObjectPropertyElementMain)
    }

    private static func get<T>(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> T? {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return nil }
        var size = UInt32(MemoryLayout<T>.size)
        let value = UnsafeMutablePointer<T>.allocate(capacity: 1)
        defer { value.deallocate() }
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, value) == noErr else { return nil }
        return value.pointee
    }

    @discardableResult
    private static func set<T>(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector, _ value: T) -> Bool {
        var addr = address(selector)
        guard AudioObjectHasProperty(device, &addr) else { return false }
        return withUnsafeBytes(of: value) { bytes in
            AudioObjectSetPropertyData(device, &addr, 0, nil, UInt32(bytes.count), bytes.baseAddress!) == noErr
        }
    }
}
