import CoreAudio
import Foundation
import IOBluetooth

actor DeviceController {
    static let shared = DeviceController()
    private var busy = false
    private let defaults = UserDefaults.standard

    enum Failure: String {
        case connect, disconnect, output, restore

        var message: LocalizedStringResource {
            switch self {
            case .connect: "Connection failed"
            case .disconnect: "Disconnect failed"
            case .output: "Output switch failed"
            case .restore: "Restore failed"
            }
        }
    }

    static func failure(for address: String, connected: Bool) -> Failure? {
        let defaults = UserDefaults.standard
        guard defaults.double(forKey: "expiry." + address) > Date.now.timeIntervalSince1970,
              let value = defaults.string(forKey: "error." + address),
              let error = Failure(rawValue: value),
              connected == (error == .disconnect || error == .output) else { return nil }
        return error
    }

    func toggle(_ address: String, route: Bool, restore: Bool) async {
        // Core Audio has a single default output, even across different widgets.
        guard !busy else { return }
        busy = true
        defer { busy = false }
        guard let device = pairedAudioDevices().first(where: {
            normalized($0.addressString ?? "") == address
        }) else { return }

        let failure = await changeConnection(device, address: address, route: route, restore: restore)
        defaults.set(failure?.rawValue, forKey: "error." + address)
        defaults.set(Date.now.timeIntervalSince1970 + 300, forKey: "expiry." + address)
    }

    private func changeConnection(_ device: IOBluetoothDevice, address: String,
                                  route: Bool, restore: Bool) async -> Failure? {
        let current = defaultOutputDeviceID()
        let key = "previous." + address
        let name = displayName(device)
        if device.isConnected() {
            let wasActive = outputID(for: device, name: name, override: false) == current
            let previous = defaults.string(forKey: key)
            guard device.closeConnection() == kIOReturnSuccess || !device.isConnected(),
                  await waitUntil({ !device.isConnected() }) else { return .disconnect }
            defaults.removeObject(forKey: key)
            guard restore, wasActive, let previous else { return nil }
            guard let target = outputs(bluetooth: false).first(where: {
                audioString($0, kAudioDevicePropertyDeviceUID) == previous
            }), await select(target) else { return .restore }
            return nil
        }

        // macOS may choose the new output before openConnection returns.
        let previous = outputs(bluetooth: false).contains(current)
            ? audioString(current, kAudioDevicePropertyDeviceUID) : nil
        guard device.openConnection() == kIOReturnSuccess || device.isConnected(),
              await waitUntil({ device.isConnected() }) else { return .connect }
        defaults.set(previous, forKey: key)
        guard route else { return nil }
        for _ in 0..<40 {
            guard device.isConnected() else { return .connect }
            if let target = outputID(for: device, name: name, override: false) {
                return await select(target) ? nil : .output
            }
            do { try await Task.sleep(for: .milliseconds(200)) } catch { break }
        }
        return .output
    }

    private func select(_ target: AudioObjectID) async -> Bool {
        guard setDefaultOutput(target) == noErr else { return false }
        return await waitUntil { defaultOutputDeviceID() == target }
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<30 {
            if condition() { return true }
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return false }
        }
        return condition()
    }
}
