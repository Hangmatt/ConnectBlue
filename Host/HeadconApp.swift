import CoreBluetooth
import SwiftUI
import WidgetKit

@main
struct HeadconApp: App {
    var body: some Scene {
        Window("Headcon", id: "setup") {
            SetupView()
        }
        .windowResizability(.contentSize)
    }
}

@Observable
private final class BluetoothAccess: NSObject, CBCentralManagerDelegate {
    private var manager: CBCentralManager?
    var state: CBManagerState = .unknown

    func request() {
        manager = CBCentralManager(delegate: self, queue: .main)
    }

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        state = central.state
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private struct SetupView: View {
    @State private var access = BluetoothAccess()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("Headcon", systemImage: "headphones")
                .font(.largeTitle.bold())
            Text("Connect or disconnect paired headphones and speakers from your desktop.")
            switch access.state {
            case .poweredOn:
                Label("Bluetooth is ready", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            case .unauthorized:
                Text("Allow Headcon in System Settings → Privacy & Security → Bluetooth.")
            case .poweredOff:
                Text("Turn on Bluetooth in System Settings.")
            case .unsupported:
                Text("Bluetooth is unavailable on this Mac.")
            default:
                Button("Check Bluetooth Access") { access.request() }
                    .buttonStyle(.borderedProminent)
            }
            Divider()
            Text("1. Control-click the desktop and choose Edit Widgets.")
            Text("2. Add Headcon, then Control-click it and choose Edit Widget.")
            Text("3. Choose a paired audio device and your output preferences.")
            Text("Add another widget for each device you want to control.")
                .foregroundStyle(.secondary)
        }
        .frame(width: 380, alignment: .leading)
        .padding(28)
    }
}
