import Foundation
import IOBluetooth
import CoreAudio
import AudioToolbox

func normalized(_ address: String) -> String {
    address.lowercased().filter(\.isHexDigit)
}

func isAudioDevice(_ device: IOBluetoothDevice) -> Bool {
    // Cached Audio Sink, Headset and Hands-Free service records.
    for uuid: UInt16 in [0x110B, 0x1108, 0x111E] {
        if device.getServiceRecord(for: IOBluetoothSDPUUID(uuid16: uuid)) != nil {
            return true
        }
    }
    // Audio/video class fallback for devices without cached service records.
    let cod = device.classOfDevice
    return (cod >> 8) & 31 == 4 && [1, 2, 4, 5, 6, 7, 8, 10].contains((cod >> 2) & 63)
}

func displayName(_ device: IOBluetoothDevice) -> String {
    device.name ?? device.addressString ?? "Bluetooth"
}

private let systemAudio = AudioObjectID(kAudioObjectSystemObject)

func property(_ selector: AudioObjectPropertySelector,
                      scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

func audioString(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var key = property(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: value))
    guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &value) == noErr,
          let value else { return nil }
    return value.takeRetainedValue() as String
}

func outputs(bluetooth: Bool) -> [AudioObjectID] {
    var key = property(kAudioHardwarePropertyDevices)
    var size: UInt32 = 0
    guard AudioObjectGetPropertyDataSize(systemAudio, &key, 0, nil, &size) == noErr, size > 0 else { return [] }
    var ids = [AudioObjectID](repeating: 0, count: Int(size) / MemoryLayout<AudioObjectID>.stride)
    guard AudioObjectGetPropertyData(systemAudio, &key, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.filter { id in
        var transport = UInt32(0)
        var bytes = UInt32(MemoryLayout<UInt32>.size)
        var type = property(kAudioDevicePropertyTransportType)
        var streams = property(kAudioDevicePropertyStreams, scope: kAudioDevicePropertyScopeOutput)
        return AudioObjectGetPropertyData(id, &type, 0, nil, &bytes, &transport) == noErr
            && [kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE].contains(transport) == bluetooth
            && AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr && bytes > 0
    }
}

func outputID(for device: IOBluetoothDevice, name: String, override: Bool) -> AudioObjectID? {
    let address = normalized(device.addressString ?? "")
    var matches: [AudioObjectID] = []
    for id in outputs(bluetooth: true) {
        let sameName = audioString(id, kAudioObjectPropertyName)?.caseInsensitiveCompare(name) == .orderedSame
        if override && !sameName { continue }
        // Some Bluetooth UIDs embed a MAC, others are opaque.
        if let uid = audioString(id, kAudioDevicePropertyDeviceUID),
           let range = uid.range(of: "(?i)([a-f0-9]{2}[:-]){5}[a-f0-9]{2}", options: .regularExpression) {
            if normalized(String(uid[range])) == address { return id }
        } else if sameName {
            matches.append(id)
        }
    }
    return matches.count == 1 ? matches.first : nil
}
func setDefaultOutput(_ id: AudioObjectID) -> OSStatus {
    if defaultOutputDeviceID() == id { return noErr }
    var key = property(kAudioHardwarePropertyDefaultOutputDevice)
    var target = id
    let size = UInt32(MemoryLayout.size(ofValue: target))
    return AudioObjectSetPropertyData(systemAudio, &key, 0, nil, size, &target)
}

func defaultOutputDeviceID() -> AudioObjectID {
    var defaultDeviceID = AudioObjectID(bitPattern: 0)
    var propertyAddress = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal,
        mElement: kAudioObjectPropertyElementMain
    )
    var dataSize = UInt32(MemoryLayout<AudioObjectID>.size)
    let status = AudioObjectGetPropertyData(
        AudioObjectID(kAudioObjectSystemObject),
        &propertyAddress,
        0,
        nil,
        &dataSize,
        &defaultDeviceID
    )
    return (status == noErr) ? defaultDeviceID : AudioObjectID(bitPattern: 0)
}
