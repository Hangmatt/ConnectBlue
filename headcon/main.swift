import AppKit
import Foundation
import IOBluetooth
import CoreAudio
import AudioToolbox

private func standardError(_ message: String) {
    FileHandle.standardError.write(Data((message + "\n").utf8))
}

private func logExecutionResult(success: Bool, message: String, options: CLIOptions? = nil) {
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/headcon.log")
    let status = success ? "SUCCESS" : "FAILURE"
    var line = "[\(Date().ISO8601Format())] \(status) | \(message)"
    if let options {
        line += " | MAC: \(options.macAddress) | Host: \(options.deviceName) | Output: \(options.outputName)"
    }
    do {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let stream = fopen(url.path, "a") else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        let written = fputs(line.replacingOccurrences(of: "\n", with: "\\n") + "\n", stream)
        guard fclose(stream) == 0, written >= 0 else { throw POSIXError(.EIO) }
    } catch {
        standardError("headcon could not append to \(url.path) — \(error.localizedDescription)")
    }
}

private func fail(_ message: String, usage: Bool = false) -> Never {
    standardError("headcon: \(message)")
    logExecutionResult(success: false, message: message)
    if usage {
        standardError("Usage: headcon [options] [MAC_ADDRESS] [DEVICE_NAME] [OUTPUT_NAME]\nRun headcon --help for options and examples.")
    }
    exit(usage ? 2 : 1)
}

private func loadSettings() -> SettingsStore {
    do {
        return try SettingsStore.load()
    } catch {
        fail("Could not read settings.plist — \(error.localizedDescription)")
    }
}

private func normalized(_ address: String) -> String {
    address.lowercased().filter(\.isHexDigit)
}

private func isAudioDevice(_ device: IOBluetoothDevice) -> Bool {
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

private func displayName(_ device: IOBluetoothDevice) -> String {
    device.name ?? device.addressString ?? "Bluetooth"
}

private func chooseInTerminal(_ names: [String]) -> Int? {
    print("Choose a device to connect:")
    for (index, name) in names.enumerated() {
        print("  \(index + 1). \(name)")
    }
    while true {
        print("Enter 1–\(names.count) or q to cancel: ", terminator: "")
        fflush(stdout)
        guard let input = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines) else {
            print()
            return nil
        }
        if input.lowercased() == "q" { return nil }
        if let number = Int(input), (1...names.count).contains(number) {
            return number - 1
        }
        print("Invalid choice. Enter a listed number or q.")
    }
}

@MainActor
private final class DeviceList: NSObject, NSTableViewDataSource, NSTableViewDelegate {
    let names: [String]

    init(names: [String]) {
        self.names = names
    }

    func numberOfRows(in tableView: NSTableView) -> Int {
        names.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let label = NSTextField(labelWithString: names[row])
        label.lineBreakMode = .byTruncatingMiddle
        label.toolTip = names[row]
        return label
    }
}

@MainActor
private func choose(_ devices: [IOBluetoothDevice], terminal: Bool) -> IOBluetoothDevice? {
    guard !devices.isEmpty else { return nil }
    let names = devices.map { "\(displayName($0)) (\($0.addressString ?? ""))" }
    if terminal {
        return chooseInTerminal(names).map { devices[$0] }
    }

    let app = NSApplication.shared
    app.setActivationPolicy(.accessory)
    let alert = NSAlert()
    alert.messageText = String(localized: "Choose a Bluetooth audio device")
    let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 400, height: min(8, CGFloat(names.count)) * 30 + 4))
    scroll.hasVerticalScroller = true
    scroll.autohidesScrollers = true
    scroll.borderType = .bezelBorder
    let table = NSTableView(frame: scroll.contentView.bounds)
    let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("device"))
    column.width = scroll.contentSize.width
    table.addTableColumn(column)
    table.headerView = nil
    table.rowHeight = 28
    table.allowsEmptySelection = false
    table.allowsMultipleSelection = false
    table.autoresizingMask = [.width]
    let list = DeviceList(names: names)
    table.dataSource = list
    table.delegate = list
    scroll.documentView = table
    alert.accessoryView = scroll
    alert.addButton(withTitle: String(localized: "Connect"))
    alert.addButton(withTitle: String(localized: "Cancel"))
    table.reloadData()
    let selected = devices.firstIndex(where: isSaved) ?? 0
    table.selectRowIndexes(IndexSet(integer: selected), byExtendingSelection: false)
    table.scrollRowToVisible(selected)
    alert.window.initialFirstResponder = table
    app.activate()
    // NSTableView holds weak references to its delegate and data source.
    let response = withExtendedLifetime(list) { alert.runModal() }
    guard response == .alertFirstButtonReturn, devices.indices.contains(table.selectedRow) else { return nil }
    return devices[table.selectedRow]
}

@MainActor
private func showHUD(_ message: String) {
    NSApplication.shared.setActivationPolicy(.accessory)
    guard let screen = NSScreen.main?.frame else { return }
    let label = NSTextField(labelWithString: message)
    label.font = .systemFont(ofSize: 18, weight: .init(rawValue: 0.3))
    label.textColor = .white
    label.lineBreakMode = .byTruncatingMiddle
    label.sizeToFit()
    let width = min(screen.width - 32, label.frame.width + 48)
    let frame = NSRect(x: screen.midX - width / 2, y: screen.minY + screen.height * 0.2,
                       width: width, height: 56)
    let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.level = .statusBar
    panel.ignoresMouseEvents = true
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    let background = NSVisualEffectView(frame: NSRect(origin: .zero, size: frame.size))
    background.material = .hudWindow
    background.state = .active
    background.appearance = NSAppearance(named: .darkAqua)
    background.wantsLayer = true
    background.layer?.cornerRadius = 14
    background.layer?.masksToBounds = true
    label.frame = NSRect(x: 24, y: (56 - label.frame.height) / 2,
                         width: width - 48, height: label.frame.height)
    background.addSubview(label)
    panel.contentView = background
    panel.orderFrontRegardless()
    RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.5))
    panel.orderOut(nil)
}

private func isSaved(_ device: IOBluetoothDevice) -> Bool {
    normalized(device.addressString ?? "") == normalized(settings.macAddress)
}

private let systemAudio = AudioObjectID(kAudioObjectSystemObject)

private func property(_ selector: AudioObjectPropertySelector,
                      scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> AudioObjectPropertyAddress {
    AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
}

private func audioString(_ id: AudioObjectID, _ selector: AudioObjectPropertySelector) -> String? {
    var key = property(selector)
    var value: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout.size(ofValue: value))
    guard AudioObjectGetPropertyData(id, &key, 0, nil, &size, &value) == noErr,
          let value else { return nil }
    return value.takeRetainedValue() as String
}

private func outputs(bluetooth: Bool) -> [AudioObjectID] {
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

private func outputID(for device: IOBluetoothDevice, name: String, override: Bool) -> AudioObjectID? {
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
private func setDefaultOutput(_ id: AudioObjectID) -> OSStatus {
    if defaultOutputDeviceID() == id { return noErr }
    var key = property(kAudioHardwarePropertyDefaultOutputDevice)
    var target = id
    let size = UInt32(MemoryLayout.size(ofValue: target))
    return AudioObjectSetPropertyData(systemAudio, &key, 0, nil, size, &target)
}

private func defaultOutputDeviceID() -> AudioObjectID {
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

private func showConnections() {
    let current = defaultOutputDeviceID()
    let outputName = current == 0 ? nil : audioString(current, kAudioObjectPropertyName)
    print("Default audio output: \(outputName ?? "Unavailable")")

    guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else {
        fail("Could not read paired Bluetooth devices. Check Bluetooth access in System Settings.")
    }
    let connected = paired.filter { $0.isConnected() && isAudioDevice($0) }
    guard !connected.isEmpty else {
        print("No Bluetooth audio devices connected.")
        return
    }
    print("Connected Bluetooth audio devices:")
    for device in connected {
        let name = displayName(device)
        let address = device.addressString ?? "address unavailable"
        let output = outputID(for: device, name: name, override: false)
        let active = current != 0 && output == current
        print("  \(name) (\(address))\(active ? " [default output]" : "")")
    }
}

/// Parsed CLI arguments and options.
struct CLIOptions {
    var macAddress: String
    var deviceName: String
    var outputName: String
    var explicitMAC: Bool
    var explicitName: Bool
    var explicitOutput: Bool
    var writeSettings: Bool = false
    var showConnections: Bool
    var showStored: Bool
    var disconnect: Bool
    var quiet: Bool
}

/// Prints CLI usage and available flag options.
func printHelpMessage() {
    let tool = (CommandLine.arguments.first as NSString?)?.lastPathComponent ?? "headcon"
    print("""
    headcon - Quick Bluetooth Device & Audio Routing Utility

    Usage:
      \(tool) [options] [MAC_ADDRESS] [DEVICE_NAME] [OUTPUT_NAME]

    To connect in Terminal, enter a device number or q to cancel. Use -m or -d to skip the prompt.
    Use -w to remember the selection.

    Options:
      -m <mac>      Bluetooth MAC address (e.g. -m 88:C9:E8:F4:23:32)
      -d <name>     Bluetooth device / host display name (e.g. -d "Headphones")
      -o <output>   Audio output device name (defaults to the device name)
      -dc, --disconnect  Disconnect the current Bluetooth output and restore the last non-Bluetooth output
      -w            Write / save specified options as persistent defaults to ~/Library/Application Support/headcon/settings.plist
      -q, --quiet   Run without dialogs or progress messages. Connect to the saved device by default.
      --show        Show connected Bluetooth audio devices and the default output
      --stored      Print saved device and output settings
      -h, --help    Show this help message

    Examples:
      \(tool) -m 88:C9:E8:F4:23:32 -d "Headphones"
      \(tool) -m 88:C9:E8:F4:23:32 -d "Headphones" -w
      \(tool) -h
      \(tool) --show
      \(tool) --stored
    """)
}

/// Parses command-line arguments for device MAC address, device name, audio output name, and write flags.
func parseArgs() -> CLIOptions {
    var mac = settings.macAddress
    var name = settings.deviceName
    var output: String? = nil
    var write = false
    var show = false
    var stored = false
    var disconnect = false
    var quiet = false
    
    var macSet = false
    var nameSet = false

    let args = Array(CommandLine.arguments.dropFirst())
    var i = 0
    func value(for flag: String) -> String {
        i += 1
        guard i < args.count, !args[i].hasPrefix("-"),
              !args[i].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            fail("Missing value for \(flag)", usage: true)
        }
        return args[i]
    }
    while i < args.count {
        let arg = args[i]
        switch arg {
        case "-m", "--mac", "--address", "-a":
            mac = value(for: arg)
            macSet = true
        case "-d", "--device", "--host", "--name", "-n":
            name = value(for: arg)
            nameSet = true
        case "-o", "--output":
            output = value(for: arg)
        case "-w", "--write", "--save", "-S":
            write = true
        case "-dc", "--disconnect":
            disconnect = true
        case "-q", "--quiet":
            quiet = true
        case "--show":
            show = true
        case "--stored":
            stored = true
        default:
            if arg.hasPrefix("-") { fail("Unknown option \(arg)", usage: true) }
            if arg.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                fail("Empty argument", usage: true)
            }
            if !macSet {
                mac = arg
                macSet = true
            } else if !nameSet {
                name = arg
                nameSet = true
            } else if output == nil {
                output = arg
            } else {
                fail("Unexpected argument \(arg)", usage: true)
            }
        }
        i += 1
    }

    if show && (stored || write) {
        fail("--show is read-only. Use --stored to view saved settings or -w --stored to update them.", usage: true)
    }
    if macSet, mac.wholeMatch(of: /(?:[0-9A-Fa-f]{12}|(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}|(?:[0-9A-Fa-f]{2}-){5}[0-9A-Fa-f]{2})/) == nil {
        fail("Invalid Bluetooth address \(mac). Expected 01:23:45:67:89:AB.", usage: true)
    }
    let finalOutput = output ?? (nameSet || macSet ? name : settings.outputName)
    return CLIOptions(
        macAddress: mac,
        deviceName: name,
        outputName: finalOutput,
        explicitMAC: macSet,
        explicitName: nameSet,
        explicitOutput: output != nil,
        writeSettings: write,
        showConnections: show,
        showStored: stored,
        disconnect: disconnect,
        quiet: quiet
    )
}


@MainActor
private func main() {
    var options = parseArgs()
    func progress(_ message: String) {
        if !options.quiet { print(message) }
    }

    var lastOutputUID = settings.lastNonBluetoothOutputUID
    func saveSettings() {
        do {
            try SettingsStore(
                macAddress: options.macAddress.trimmingCharacters(in: .whitespacesAndNewlines),
                deviceName: options.deviceName.trimmingCharacters(in: .whitespacesAndNewlines),
                outputName: options.outputName.trimmingCharacters(in: .whitespacesAndNewlines),
                lastNonBluetoothOutputUID: lastOutputUID
            ).save()
        } catch {
            fail("Could not save settings.plist — \(error.localizedDescription)")
        }
        progress("Saved \(options.deviceName) (\(options.macAddress)) to ~/Library/Application Support/headcon/settings.plist")
    }
    if options.showConnections {
        showConnections()
        return
    }
    if options.showStored {
        if options.writeSettings {
            saveSettings()
        }
        let settings = loadSettings()
        print("headcon default settings")
        print("  -m \(settings.macAddress)")
        print("  -d \(settings.deviceName)")
        print("  -o \(settings.outputName)")
        return
    }

    func finish(_ success: Bool, _ detail: String) {
        let message: String
        if options.disconnect {
            message = success ? String(localized: "\(options.deviceName) disconnected") : String(localized: "Disconnect Failed")
        } else {
            message = success ? String(localized: "\(options.deviceName) connected") : String(localized: "Connection Failed")
        }
        let result = "\(message) — \(detail)"
        if success { print(result) } else { standardError(result) }
        logExecutionResult(success: success, message: detail, options: options)
        if !options.quiet { showHUD(message) }
        if !success { exit(1) }
    }

    let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] ?? []
    let device: IOBluetoothDevice
    let useSavedDevice = options.quiet && !options.disconnect && !options.explicitName && !options.explicitMAC
    if options.disconnect {
        let current = defaultOutputDeviceID()
        guard outputs(bluetooth: true).contains(current) else {
            return finish(false, "The current audio output is not a Bluetooth device.")
        }
        let matches = paired.filter { candidate in
            guard candidate.isConnected() else { return false }
            let name = displayName(candidate)
            if options.explicitMAC && normalized(candidate.addressString ?? "") != normalized(options.macAddress) {
                return false
            }
            if options.explicitName && name.caseInsensitiveCompare(options.deviceName) != .orderedSame {
                return false
            }
            return outputID(for: candidate, name: name, override: false) == current
        }
        guard matches.count == 1, let match = matches.first else {
            return finish(false, "Could not uniquely match the current Bluetooth output to a connected device.")
        }
        device = match
    } else if options.explicitMAC || options.explicitName || useSavedDevice {
        let matches = paired.filter {
            (options.explicitMAC || useSavedDevice)
                ? normalized($0.addressString ?? "") == normalized(options.macAddress)
                : displayName($0).caseInsensitiveCompare(options.deviceName) == .orderedSame
        }
        guard matches.count == 1, let match = matches.first else {
            if useSavedDevice {
                return finish(false, "Saved device unavailable. Run headcon -w in Terminal to choose a paired device.")
            }
            return finish(false, "Expected one paired device matching the target, found \(matches.count)")
        }
        device = match
    } else {
        let audio = paired.filter(isAudioDevice).sorted {
            displayName($0).localizedStandardCompare(displayName($1)) == .orderedAscending
        }
        guard !audio.isEmpty else { return finish(false, "No paired Bluetooth audio devices found") }
        let connected = audio.filter { $0.isConnected() }
        let current = defaultOutputDeviceID()
        let terminal = !options.quiet && isatty(STDIN_FILENO) == 1
        if !terminal, let preferred = connected.first(where: {
            outputID(for: $0, name: displayName($0), override: false) == current
        }) ?? connected.first(where: isSaved) ?? (connected.count == 1 ? connected.first : nil) {
            device = preferred
        } else {
            let candidates = !terminal && !connected.isEmpty ? connected : audio
            guard let selection = choose(candidates, terminal: terminal) else {
                print("Cancelled. Audio output unchanged.")
                return
            }
            device = selection
        }
    }

    options.macAddress = device.addressString ?? options.macAddress
    if !options.explicitName { options.deviceName = displayName(device) }
    if !options.explicitOutput {
        options.outputName = isSaved(device) && !options.explicitName ? settings.outputName : options.deviceName
    }
    if options.disconnect && !device.isConnected() {
        return finish(false, "\(options.deviceName) is already disconnected")
    }

    // macOS may change the default as soon as the Bluetooth connection opens.
    let current = defaultOutputDeviceID()
    if outputs(bluetooth: false).contains(current),
       let uid = audioString(current, kAudioDevicePropertyDeviceUID) {
        lastOutputUID = uid
    }
    if options.writeSettings {
        saveSettings()
    } else if lastOutputUID != settings.lastNonBluetoothOutputUID {
        var updated = settings
        updated.lastNonBluetoothOutputUID = lastOutputUID
        do {
            try updated.save()
        } catch {
            return finish(false, "Could not remember audio output — \(error.localizedDescription)")
        }
    }

    if options.disconnect {
        progress("Disconnecting \(options.deviceName)…")
        guard outputID(for: device, name: displayName(device), override: false) == defaultOutputDeviceID() else {
            return finish(false, "The audio output changed. No device was disconnected.")
        }
        let status = device.closeConnection()
        guard status == kIOReturnSuccess || !device.isConnected() else {
            return finish(false, "Bluetooth disconnection returned \(status)")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 10
        while device.isConnected() && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
        }
        guard !device.isConnected() else { return finish(false, "Bluetooth disconnection timed out") }

        let available = outputs(bluetooth: false)
        let saved = lastOutputUID.flatMap { uid in
            available.first { audioString($0, kAudioDevicePropertyDeviceUID) == uid }
        }
        let active = defaultOutputDeviceID()
        guard let target = saved ?? available.first(where: { $0 == active }) ?? available.first else {
            return finish(false, "Bluetooth disconnected, but no non-Bluetooth output is available")
        }
        let name = audioString(target, kAudioObjectPropertyName) ?? "device \(target)"
        if saved == nil { progress("Previous output unavailable. Using \(name).") }
        let result = setDefaultOutput(target)
        guard result == noErr else {
            return finish(false, "Bluetooth disconnected, but CoreAudio could not select \(name) (\(result))")
        }
        for _ in 0..<30 {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            if defaultOutputDeviceID() == target {
                return finish(true, "Verified default output \(name)")
            }
        }
        return finish(false, "Bluetooth disconnected, but could not verify output \(name)")
    }

    if !device.isConnected() {
        progress("Connecting to \(options.deviceName)…")
        let status = device.openConnection()
        guard status == kIOReturnSuccess || device.isConnected() else {
            return finish(false, "Bluetooth connection returned \(status)")
        }
        let deadline = ProcessInfo.processInfo.systemUptime + 20
        while !device.isConnected() && ProcessInfo.processInfo.systemUptime < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
        }
    }
    guard device.isConnected() else { return finish(false, "Bluetooth connection timed out") }

    progress("Bluetooth connected. Waiting for audio output \(options.outputName)…")
    // CoreAudio may publish the output several seconds after Bluetooth connects.
    let deadline = ProcessInfo.processInfo.systemUptime + 10
    while ProcessInfo.processInfo.systemUptime < deadline {
        guard device.isConnected() else { return finish(false, "Bluetooth disconnected") }
        if let id = outputID(for: device, name: options.outputName, override: options.explicitOutput) {
            if defaultOutputDeviceID() != id {
                guard device.isConnected() else { return finish(false, "Bluetooth disconnected") }
                let status = setDefaultOutput(id)
                guard status == noErr else { return finish(false, "CoreAudio returned \(status)") }
            }
            for _ in 0..<20 {
                guard device.isConnected() else { return finish(false, "Bluetooth disconnected") }
                if defaultOutputDeviceID() == id {
                    return finish(true, "Verified default output \(options.outputName)")
                }
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            return finish(false, "Default output verification timed out")
        }
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.5))
    }
    finish(false, "Bluetooth output \(options.outputName) did not become available")
}

if CommandLine.arguments.dropFirst().contains(where: { ["-h", "--help", "-?"].contains($0) }) || CommandLine.arguments.dropFirst().first == "help" {
    printHelpMessage()
    exit(0)
}
private let settings = loadSettings()

MainActor.assumeIsolated {
    main()
}
