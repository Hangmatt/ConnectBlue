import AppIntents
import CoreBluetooth
import IOBluetooth
import WidgetKit

struct AudioDevice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Bluetooth Audio Device"
    static let defaultQuery = DeviceQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "…\(String(id.suffix(4)))")
    }
}

struct DeviceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [AudioDevice] {
        let devices = try await suggestedEntities()
        return devices.filter { identifiers.contains($0.id) }
    }

    func suggestedEntities() async throws -> [AudioDevice] {
        pairedAudioDevices().compactMap { device in
            guard let address = device.addressString else { return nil }
            return AudioDevice(id: normalized(address), name: displayName(device))
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

func pairedAudioDevices() -> [IOBluetoothDevice] {
    guard CBManager.authorization == .allowedAlways else { return [] }
    return (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []).filter(isAudioDevice)
}

struct ConfigurationAppIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Headcon Settings"

    @Parameter(title: "Bluetooth Device")
    var device: AudioDevice?

    @Parameter(title: "Switch Audio Output", default: true)
    var route: Bool

    @Parameter(title: "Restore Previous Output", default: true)
    var restore: Bool
}

struct ToggleDevice: AppIntent {
    static let title: LocalizedStringResource = "Toggle Bluetooth Audio"
    static let isDiscoverable = false

    @Parameter(title: "Device Address")
    var address: String
    @Parameter(title: "Switch Audio Output")
    var route: Bool
    @Parameter(title: "Restore Previous Output")
    var restore: Bool

    init() {}

    init(device: AudioDevice, configuration: ConfigurationAppIntent) {
        address = device.id
        route = configuration.route
        restore = configuration.restore
    }

    func perform() async throws -> some IntentResult {
        await DeviceController.shared.toggle(address, route: route, restore: restore)
        WidgetCenter.shared.reloadTimelines(ofKind: "headcon_widget")
        return .result()
    }
}
