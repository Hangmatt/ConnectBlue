import Foundation

struct SettingsStore: Codable {
    let macAddress: String
    let deviceName: String
    let outputName: String
    var lastNonBluetoothOutputUID: String?

    private static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/headcon/settings.plist")

    static func load() throws -> SettingsStore {
        do {
            return try PropertyListDecoder().decode(Self.self, from: Data(contentsOf: url))
        } catch CocoaError.fileReadNoSuchFile {
            // Keep previous device choices until the first save in the new location.
            let previous = UserDefaults(suiteName: "com.hangmatt.headcon")
            previous?.addSuite(named: "com.hangmatt.connectblue")
            let name = previous?.string(forKey: "deviceName") ?? "WH-1000XM4"
            return Self(
                macAddress: previous?.string(forKey: "macAddress") ?? "88:C9:E8:F4:23:32",
                deviceName: name,
                outputName: previous?.string(forKey: "outputName") ?? name
            )
        }
    }

    func save() throws {
        try FileManager.default.createDirectory(at: Self.url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try PropertyListEncoder().encode(self).write(to: Self.url, options: .atomic)
    }
}
