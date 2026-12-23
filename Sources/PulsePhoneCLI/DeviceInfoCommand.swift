import PulsePhoneSDK
import struct PulsePhoneClientCore.DeviceInfoResult
import PulsePhoneSharedDefinitions

public struct DeviceInfoCommand: Sendable {
    private let queries: PulsePhoneDiscovery

    package init(queries: PulsePhoneDiscovery) {
        self.queries = queries
    }

    public func run(
        canonicalUDID: CanonicalUDID? = nil,
        outputMode: LocalDeviceCommandOutputMode
    ) throws -> String {
        let result = try queries.deviceInfo(canonicalUDID: canonicalUDID)
        return try Self.render(result, outputMode: outputMode)
    }

    static func render(_ result: DeviceInfoResult, outputMode: LocalDeviceCommandOutputMode) throws -> String {
        switch outputMode {
        case .json:
            return try LocalDeviceCommandRendering.json(result)
        case .human:
            return [
                "UDID: \(result.canonicalUDID.rawValue)",
                "Name: \(LocalDeviceCommandRendering.value(result.name))",
                "Class: \(result.deviceClass)",
                "OS: \(result.osVersion)",
                "Build: \(result.osBuild)",
                "Probe provenance: \(result.probeProvenance.rawValue)",
            ].joined(separator: "\n")
        }
    }
}
