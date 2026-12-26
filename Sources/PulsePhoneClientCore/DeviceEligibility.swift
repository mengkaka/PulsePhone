public enum DeviceEligibility: Sendable {
    public static let defaultDeviceClasses: [String] = ["iPhone", "iPad"]

    public static func isDefaultEligible(
        _ device: USBDiscoveredDevice
    ) -> Bool {
        device.facts.deviceClass == "iPhone" || device.facts.deviceClass == "iPad"
    }

    public static func defaultEligibleDevices(
        in snapshot: USBDiscoverySnapshot
    ) -> [USBDiscoveredDevice] {
        // Prioritize USB iPhones over USB iPads while preserving canonical UDID
        // ASCII byte order within each class.
        let iphones = snapshot.devices.filter { $0.facts.deviceClass == "iPhone" }
        let ipads = snapshot.devices.filter { $0.facts.deviceClass == "iPad" }
        return iphones + ipads
    }
}
