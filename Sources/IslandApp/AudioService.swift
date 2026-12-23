import CoreAudio
import Foundation

struct AudioDevice: Identifiable, Hashable {
    let id: AudioDeviceID
    let name: String
}

enum AudioDirection {
    case input, output

    var scope: AudioObjectPropertyScope {
        self == .input ? kAudioDevicePropertyScopeInput : kAudioDevicePropertyScopeOutput
    }

    var defaultSelector: AudioObjectPropertySelector {
        self == .input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice
    }
}

enum AudioService {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal,
                                _ element: AudioObjectPropertyElement = kAudioObjectPropertyElementMain) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: element)
    }

    private static func readID(_ object: AudioObjectID, _ property: AudioObjectPropertyAddress) -> AudioDeviceID? {
        var property = property
        var value = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(object, &property, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    private static func name(_ device: AudioDeviceID) -> String {
        var property = address(kAudioObjectPropertyName)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr,
              let value else { return "Устройство \(device)" }
        return value.takeRetainedValue() as String
    }

    static func devices(_ direction: AudioDirection) -> [AudioDevice] {
        var property = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &property, 0, nil, &size) == noErr, size > 0 else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        let status = ids.withUnsafeMutableBytes { bytes in
            AudioObjectGetPropertyData(system, &property, 0, nil, &size, bytes.baseAddress!)
        }
        guard status == noErr else { return [] }
        return ids.compactMap { id in
            var streams = address(kAudioDevicePropertyStreams, direction.scope)
            var streamSize: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &streamSize) == noErr, streamSize > 0 else { return nil }
            return AudioDevice(id: id, name: name(id))
        }.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    static func defaultDevice(_ direction: AudioDirection) -> AudioDeviceID? {
        readID(system, address(direction.defaultSelector))
    }

    static func select(_ device: AudioDeviceID, direction: AudioDirection) -> Bool {
        var property = address(direction.defaultSelector)
        var value = device
        return AudioObjectSetPropertyData(system, &property, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &value) == noErr
    }

    private static func volumeProperties(_ device: AudioDeviceID, direction: AudioDirection) -> [AudioObjectPropertyAddress] {
        let elements: [AudioObjectPropertyElement] = [kAudioObjectPropertyElementMain, 1, 2]
        let available = elements.map { address(kAudioDevicePropertyVolumeScalar, direction.scope, $0) }
            .filter { property in
                var property = property
                return AudioObjectHasProperty(device, &property)
            }
        if let master = available.first, master.mElement == kAudioObjectPropertyElementMain { return [master] }
        return available
    }

    static func volume(_ device: AudioDeviceID, direction: AudioDirection) -> Double? {
        let values = volumeProperties(device, direction: direction).compactMap { property -> Double? in
            var property = property
            var value: Float32 = 0
            var size = UInt32(MemoryLayout<Float32>.size)
            guard AudioObjectGetPropertyData(device, &property, 0, nil, &size, &value) == noErr else { return nil }
            return Double(value)
        }
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +) / Double(values.count)
    }

    static func canSetVolume(_ device: AudioDeviceID, direction: AudioDirection) -> Bool {
        volumeProperties(device, direction: direction).contains { property in
            var property = property
            var settable = DarwinBoolean(false)
            return AudioObjectIsPropertySettable(device, &property, &settable) == noErr && settable.boolValue
        }
    }

    static func setVolume(_ value: Double, device: AudioDeviceID, direction: AudioDirection) {
        var scalar = Float32(min(1, max(0, value)))
        for var property in volumeProperties(device, direction: direction) {
            var settable = DarwinBoolean(false)
            guard AudioObjectIsPropertySettable(device, &property, &settable) == noErr, settable.boolValue else { continue }
            _ = AudioObjectSetPropertyData(device, &property, 0, nil, UInt32(MemoryLayout<Float32>.size), &scalar)
        }
    }
}
