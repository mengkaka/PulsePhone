import PulsePhoneSDK
import struct PulsePhoneClientCore.DeviceStatusResult
import PulsePhoneSharedDefinitions

public struct DeviceStatusCommand: Sendable {
    private let queries: PulsePhoneDiscovery

    package init(queries: PulsePhoneDiscovery) {
        self.queries = queries
    }

    public func run(
        canonicalUDID: CanonicalUDID? = nil,
        outputMode: LocalDeviceCommandOutputMode
    ) throws -> String {
        let result = try queries.deviceStatus(canonicalUDID: canonicalUDID)
        return try Self.render(result, outputMode: outputMode)
    }

    static func render(_ result: DeviceStatusResult, outputMode: LocalDeviceCommandOutputMode) throws -> String {
        switch outputMode {
        case .json:
            return try LocalDeviceCommandRendering.json(result)
        case .human:
            return [
                "UDID: \(result.canonicalUDID.rawValue)",
                "Name: \(LocalDeviceCommandRendering.value(result.name))",
                "Condition: \(result.condition.rawValue)",
            ].joined(separator: "\n")
        }
    }
}
