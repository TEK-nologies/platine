import Foundation
import IOBluetooth

struct AirPodsInfo: Equatable {
    var name: String
    var left: Int?
    var right: Int?
    var caseLevel: Int?
    var single: Int?

    /// « G 80 % · D 75 % » ou « 90 % » pour un casque.
    var summary: String {
        if let left, let right { return "G \(left)% · D \(right)%" }
        if let single { return "\(single)%" }
        if let left { return "\(left)%" }
        if let right { return "\(right)%" }
        return String(localized: "Connectés")
    }
}

/// Détecte la connexion d'AirPods / Beats et lit leur batterie via system_profiler.
final class AirPodsMonitor: NSObject, ObservableObject {
    static let shared = AirPodsMonitor()

    @Published private(set) var lastConnected: AirPodsInfo?
    private var connectNotification: IOBluetoothUserNotification?

    func start() {
        connectNotification = IOBluetoothDevice.register(forConnectNotifications: self,
                                                         selector: #selector(deviceConnected(_:device:)))
    }

    @objc private func deviceConnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        let name = device.name ?? ""
        guard Self.isHeadphones(name) else { return }
        device.register(forDisconnectNotification: self, selector: #selector(deviceDisconnected(_:device:)))
        // La batterie n'est publiée qu'après quelques secondes de connexion.
        DispatchQueue.global().asyncAfter(deadline: .now() + 2.5) {
            let info = Self.readBattery(named: name) ?? AirPodsInfo(name: name)
            DispatchQueue.main.async { self.lastConnected = info }
        }
    }

    @objc private func deviceDisconnected(_ note: IOBluetoothUserNotification, device: IOBluetoothDevice) {
        if lastConnected?.name == device.name { lastConnected = nil }
        note.unregister()
    }

    private static func isHeadphones(_ name: String) -> Bool {
        let n = name.lowercased()
        return n.contains("airpods") || n.contains("beats") || n.contains("powerbeats")
    }

    private static func readBattery(named name: String) -> AirPodsInfo? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/sbin/system_profiler")
        process.arguments = ["SPBluetoothDataType", "-json"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let section = (root["SPBluetoothDataType"] as? [[String: Any]])?.first,
              let connected = section["device_connected"] as? [[String: Any]] else { return nil }

        for entry in connected {
            for (deviceName, value) in entry where deviceName == name {
                guard let props = value as? [String: Any] else { continue }
                func level(_ key: String) -> Int? {
                    guard let s = props[key] as? String else { return nil }
                    return Int(s.filter(\.isNumber))
                }
                return AirPodsInfo(name: name,
                                   left: level("device_batteryLevelLeft"),
                                   right: level("device_batteryLevelRight"),
                                   caseLevel: level("device_batteryLevelCase"),
                                   single: level("device_batteryLevelMain"))
            }
        }
        return nil
    }
}
