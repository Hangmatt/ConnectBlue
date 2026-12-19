# headcon

A small macOS utility that connects to a specific Bluetooth audio device and (once connected) switches the system’s default audio output to that device.

It uses:
- `IOBluetooth` to locate and connect to a device by MAC address
- `CoreAudio` to read and set the system default output device

> Platform: macOS

## Release products

Select **Headcon Release** in Xcode and press **⌘B**. Open the `Release/` folder beside `headcon.xcodeproj` to access `Headcon.app`, the `headcon` CLI, `headcon WidgetExtension.appex`, and their debug symbols. The app already includes the widget. This build leaves the system-wide CLI installation unchanged.

## Desktop widget

On macOS 26.3 or later, run the **HeadconApp** scheme in Xcode and click **Check Bluetooth Access**. Allow Bluetooth access when prompted. Pair your headphones or speakers in System Settings first.

Control-click the desktop, choose **Edit Widgets**, and add Headcon. Control-click the widget and choose **Edit Widget** to select a paired device. Add a separate widget for each device.

Click the widget to toggle the selected connection. **Switch Audio Output** selects that device after connecting. Turning it off leaves routing to macOS, which may switch automatically. **Restore Previous Output** reselects the non-Bluetooth output remembered at connection time if the headphones were still the active output when disconnected. Both options default to on. Widget choices are independent of CLI settings.

External connection changes appear on the next WidgetKit refresh. Each click checks the current connection before acting.

## Why this exists
When you have a favorite Bluetooth headset or speaker, macOS doesn’t always reconnect it on demand or make it the default output. This tool automates both steps: connect the device and set it as the default output if it’s a Bluetooth device that matches the expected name.

## Features
- Connect to a Bluetooth device by MAC address
- Poll with a timeout until the device reports as connected
- Verify the default output is a Bluetooth device with the expected name
- Switch the default audio output to the target device when needed

## Requirements
- macOS with Bluetooth available
- Xcode (recommended) to build and run
- Bluetooth permission granted to the app (System Settings → Privacy & Security → Bluetooth)


## Permissions and notes
- On first run, macOS may prompt you to allow Bluetooth access for the app/binary. You must allow it for connections to work.
- If you package this as a sandboxed app, ensure the proper Bluetooth entitlements/usage descriptions.
- `IOBluetooth` is a legacy framework but remains commonly used on macOS for classic Bluetooth device control. For BLE-only scenarios, `CoreBluetooth` is typical, but audio profiles (A2DP/HFP) are classic Bluetooth and managed at the system level.

## CLI usage

Run `headcon` in Terminal to list paired Bluetooth audio devices. Enter a number and press Return to select a device, or enter `q` to cancel. Explicit targets and quiet mode skip the prompt. Outside Terminal, the graphical picker shows a scrollable list when a choice is needed.

- `headcon -w` remembers the selection for future runs.
- `headcon --disconnect` or `headcon -dc` disconnects only the current Bluetooth output without prompting. If you supply `-d` or `-m`, the current output must match.
- headcon remembers the last non-Bluetooth output it sees before connecting or disconnecting, even without `-w`. If that output is unavailable, it keeps the current non-Bluetooth output or selects another available non-Bluetooth output.
- `headcon -d "Headphones"` targets a unique paired name directly.
- `headcon -m 01:23:45:67:89:AB` targets a paired address directly.
- Add `-o "Output Name"` to specify the CoreAudio output name.
- Use `--show` for connected Bluetooth audio devices and the current default output, `--stored` for saved settings, or `--help` for usage.

After the connection request returns, the CLI waits up to 20 seconds for Bluetooth and another 10 seconds for the audio output. It rechecks connectivity before switching and verifies the default output. A temporary HUD displays “Device name connected” or “Connection Failed” for 1.5 seconds. Details are logged to `~/Library/Logs/headcon.log`.

## Apple Shortcuts on macOS

Use the installed Release build. Run `headcon -w` in Terminal to remember your headphones, then check the saved address with `headcon --stored`.

Create two shortcuts in the Shortcuts app. Add **Run Shell Script** to each, select **zsh**, and paste the corresponding line. The same commands are in the project's `Shortcuts/` folder.

| Shortcut name | Shell script |
|---|---|
| Headcon Connect | `/usr/local/bin/headcon --quiet` |
| Headcon Disconnect | `/usr/local/bin/headcon --quiet --disconnect` |

If prompted, allow running scripts in Shortcuts settings and grant Bluetooth access. Add **Show Result** to display the command output, or pass it to the next action.

Connect uses the saved address. Disconnect targets only the current Bluetooth output and restores the previous non-Bluetooth output. To require the same device, append `-d "Studio Headphones"` or `-m 01:23:45:67:89:AB` to both commands. Quiet mode (`--quiet` or `-q`) skips the picker, progress messages, and status overlay. Errors go to standard error and stop the shell action.

## Original standalone Swift example

This older example illustrates the underlying APIs. See `headcon/main.swift` for the current CLI and its connection checks.

```swift
import Foundation
import IOBluetooth
import CoreAudio

// Replace with your device's Bluetooth MAC address and display name
let deviceAddress = "XX-XX-XX-XX-XX-XX"
let deviceName = "Your Bluetooth Device Name"
let connectTimeout: TimeInterval = 20.0
let pollInterval: TimeInterval = 0.5

func connectBluetoothDevice(addressString: String, timeout: TimeInterval, pollInterval: TimeInterval) -> Bool {
    guard let btAddress = IOBluetoothDevice.addressStringToDeviceAddress(addressString) else {
        print("Invalid Bluetooth address format: \(addressString)")
        return false
    }
    guard let device = IOBluetoothDevice(withAddress: &btAddress) else {
        print("Could not find device with address \(addressString)")
        return false
    }

    if device.isConnected() {
        print("Device \(device.name ?? "Unknown") is already connected.")
        return true
    }

    let openResult = device.openConnection()
    if openResult != kIOReturnSuccess {
        print("Failed to open connection to \(device.addressString ?? addressString), error: \(openResult)")
        return false
    }
    print("Connecting to \(device.name ?? addressString)...")

    let startTime = Date()
    while !device.isConnected() {
        if Date().timeIntervalSince(startTime) > timeout {
            print("Timeout waiting for device to connect.")
            device.closeConnection()
            return false
        }
        usleep(useconds_t(pollInterval * 1_000_000))
    }
    print("Device connected: \(device.name ?? addressString)")
    return true
}

func getAllAudioDevices() -> [AudioDeviceID] {
    var propertySize: UInt32 = 0
    var status = AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject),
                                                &AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                                            mScope: kAudioObjectPropertyScopeGlobal,
                                                                            mElement: kAudioObjectPropertyElementMaster),
                                                0, nil,
                                                &propertySize)
    if status != noErr {
        return []
    }
    let deviceCount = Int(propertySize) / MemoryLayout<AudioDeviceID>.size
    var devices = [AudioDeviceID](repeating: 0, count: deviceCount)
    status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                        &AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
                                                                    mScope: kAudioObjectPropertyScopeGlobal,
                                                                    mElement: kAudioObjectPropertyElementMaster),
                                        0, nil,
                                        &propertySize,
                                        &devices)
    if status != noErr {
        return []
    }
    return devices
}

func getDeviceName(_ device: AudioDeviceID) -> String? {
    var name: CFString = "" as CFString
    var propertySize = UInt32(MemoryLayout<CFString>.size)
    var address = AudioObjectPropertyAddress(mSelector: kAudioObjectPropertyName,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMaster)
    let status = AudioObjectGetPropertyData(device, &address, 0, nil, &propertySize, &name)
    if status == noErr {
        return name as String
    }
    return nil
}

func getDeviceTransportType(_ device: AudioDeviceID) -> UInt32? {
    var transportType: UInt32 = 0
    var propertySize = UInt32(MemoryLayout<UInt32>.size)
    var address = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyTransportType,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMaster)
    let status = AudioObjectGetPropertyData(device, &address, 0, nil, &propertySize, &transportType)
    if status == noErr {
        return transportType
    }
    return nil
}

func isDefaultOutput(for expectedName: String) -> Bool {
    var defaultDeviceID = AudioDeviceID(0)
    var propertySize = UInt32(MemoryLayout<AudioDeviceID>.size)
    var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                             mScope: kAudioObjectPropertyScopeGlobal,
                                             mElement: kAudioObjectPropertyElementMaster)
    let status = AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                            &address, 0, nil, &propertySize, &defaultDeviceID)
    if status != noErr {
        return false
    }
    guard let name = getDeviceName(defaultDeviceID) else {
        return false
    }

    guard let transportType = getDeviceTransportType(defaultDeviceID) else {
        return false
    }

    let kAudioDeviceTransportTypeBluetooth: UInt32 = {
        #if os(macOS)
        if #available(macOS 10.13, *) {
            return UInt32(kAudioDeviceTransportTypeBluetooth)
        } else {
            return FourCharCode("blut")
        }
        #else
        return FourCharCode("blut")
        #endif
    }()

    if transportType != kAudioDeviceTransportTypeBluetooth {
        return false
    }

    return name == expectedName
}

func setDefaultOutput(named desiredName: String) -> Bool {
    let devices = getAllAudioDevices()
    for device in devices {
        if let name = getDeviceName(device), name == desiredName {
            var deviceID = device
            var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                                     mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMaster)
            let status = AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject),
                                                    &address,
                                                    0, nil,
                                                    UInt32(MemoryLayout<AudioDeviceID>.size),
                                                    &deviceID)
            if status == noErr {
                print("Set default audio output to: \(name)")
                return true
            } else {
                print("Failed to set default audio output, error: \(status)")
                return false
            }
        }
    }
    print("Could not find audio device named: \(desiredName)")
    return false
}

// Main flow
if connectBluetoothDevice(addressString: deviceAddress, timeout: connectTimeout, pollInterval: pollInterval) {
    if isDefaultOutput(for: deviceName) {
        print("Device \(deviceName) is already the default audio output.")
    } else {
        if setDefaultOutput(named: deviceName) {
            print("Default output switched to \(deviceName).")
        } else {
            print("Failed to switch default audio output.")
        }
    }
} else {
    print("Failed to connect to Bluetooth device.")
}
