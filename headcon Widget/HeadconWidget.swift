import AppIntents
import CoreBluetooth
import IOBluetooth
import SwiftUI
import WidgetKit

struct DeviceEntry: TimelineEntry {
    let date = Date()
    let configuration: ConfigurationAppIntent
    let connected: Bool
    let notice: LocalizedStringResource?
    let available: Bool

    init(_ configuration: ConfigurationAppIntent, preview: Bool = false) {
        self.configuration = configuration
        if preview {
            connected = true
            notice = nil
            available = false
            return
        }
        let device = pairedAudioDevices().first {
            normalized($0.addressString ?? "") == configuration.device?.id
        }
        connected = device?.isConnected() == true
        let powered = device != nil && IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
        available = powered
        if CBManager.authorization != .allowedAlways {
            notice = "Open Headcon to allow Bluetooth"
        } else if configuration.device == nil {
            notice = "Choose a device in Edit Widget"
        } else if device != nil && !powered {
            notice = "Turn on Bluetooth"
        } else if let id = configuration.device?.id, device != nil {
            notice = DeviceController.failure(for: id, connected: connected)?.message
        } else {
            notice = "Device unavailable"
        }
    }
}

struct Provider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> DeviceEntry {
        DeviceEntry(ConfigurationAppIntent(), preview: true)
    }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> DeviceEntry {
        DeviceEntry(configuration, preview: context.isPreview)
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<DeviceEntry> {
        Timeline(entries: [DeviceEntry(configuration)], policy: .after(.now.addingTimeInterval(300)))
    }
}

struct HeadconWidgetEntryView: View {
    let entry: DeviceEntry

    var body: some View {
        if entry.available, let device = entry.configuration.device {
            Button(intent: ToggleDevice(device: device, configuration: entry.configuration)) {
                face
            }
            .buttonStyle(.plain)
            .accessibilityHint(entry.connected ? Text("Disconnect") : Text("Connect"))
        } else {
            face
        }
    }

    private var face: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Image(systemName: "headphones")
                    .font(.title)
                Spacer()
                Image(systemName: "power.circle.fill")
                    .font(.title2)
                    .foregroundStyle(entry.connected ? Color.green : Color.secondary)
            }
            .accessibilityHidden(true)
            Spacer(minLength: 0)
            if let device = entry.configuration.device {
                Text(verbatim: device.name).font(.headline).lineLimit(2)
            } else {
                Text("Headcon").font(.headline)
            }
            if entry.available || entry.connected {
                Text(entry.connected ? "Connected" : "Disconnected")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if let notice = entry.notice {
                Text(notice).font(.caption).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }
}

struct HeadconWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "headcon_widget", intent: ConfigurationAppIntent.self, provider: Provider()) { entry in
            HeadconWidgetEntryView(entry: entry)
                .containerBackground(.fill.tertiary, for: .widget)
        }
        .configurationDisplayName("Headcon")
        .description("Connect or disconnect a paired Bluetooth audio device.")
        .supportedFamilies([.systemSmall, .systemMedium])
        .contentMarginsDisabled()
    }
}
