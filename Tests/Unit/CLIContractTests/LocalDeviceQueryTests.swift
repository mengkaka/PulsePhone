@testable import PulsePhoneSDK
import Foundation
import PulsePhoneCLI
@testable import PulsePhoneClientCore
import PulsePhoneSharedDefinitions
import XCTest

final class LocalDeviceQueryTests: XCTestCase {
    func testDevicesAreSortedAndNeverTruncated() throws {
        let provider = RecordingFactsProvider(
            rawDevices: [
                raw(2, "BBBB"),
                raw(1, "AAAA"),
                raw(3, "CCCC", transport: .network),
            ],
            results: [
                1: facts(udid: "AAAA", name: "Alpha"),
                2: facts(udid: "BBBB", name: "Beta", osVersion: "26.5"),
            ]
        )
        let result = try LocalDeviceQueries(
            discovery: USBDeviceDiscovery(factsProvider: provider)
        ).devices()

        XCTAssertEqual(result.devices.map(\.canonicalUDID.rawValue), ["AAAA", "BBBB"])
        XCTAssertEqual(result.devices.map(\.name), ["Alpha", "Beta"])
        XCTAssertFalse(result.truncated)
        XCTAssertEqual(provider.probedDeviceIDs, [2, 1])
    }

    func testDeviceInfoUsesExplicitTargetWithoutCompatibilityFallback() throws {
        let snapshot = try makeSnapshot([
            device("AAAA", deviceClass: "iPad"),
            device("BBBB", name: "Chosen"),
        ])
        let result = try LocalDeviceQueries(snapshot: snapshot).deviceInfo(
            canonicalUDID: CanonicalUDID(canonicalString: "BBBB")
        )

        XCTAssertEqual(result.canonicalUDID.rawValue, "BBBB")
        XCTAssertEqual(result.name, "Chosen")
        XCTAssertEqual(result.probeProvenance, .snapshot)
    }

    func testDeviceInfoDefaultUsesCanonicalFirstEligibleIPhone() throws {
        let snapshot = try makeSnapshot([
            device("AAAA", deviceClass: "iPad"),
            device("BBBB", name: "First iPhone"),
            device("CCCC", name: "Second iPhone"),
        ])
        let result = try LocalDeviceQueries(snapshot: snapshot).deviceInfo()
        XCTAssertEqual(result.canonicalUDID.rawValue, "BBBB")
    }

    func testDeviceInfoWithOnlyIPadsConnectedSelectsCanonicalFirstIPad() throws {
        let queries = LocalDeviceQueries(snapshot: try makeSnapshot([
            device("BBBB", name: "Second Pad", deviceClass: "iPad"),
            device("AAAA", name: "First Pad", deviceClass: "iPad"),
        ]))
        let info = try queries.deviceInfo()
        XCTAssertEqual(info.canonicalUDID.rawValue, "AAAA")
        XCTAssertEqual(info.deviceClass, "iPad")
        XCTAssertEqual(info.name, "First Pad")

        let status = try queries.deviceStatus()
        XCTAssertEqual(status.canonicalUDID.rawValue, "AAAA")
        XCTAssertEqual(status.name, "First Pad")

        let unsupportedOnly = LocalDeviceQueries(snapshot: try makeSnapshot([
            device("CCCC", name: "Pod", deviceClass: "iPod"),
        ]))
        XCTAssertThrowsError(try unsupportedOnly.deviceInfo()) { error in
            XCTAssertEqual(error as? LocalDeviceQueryError, .noDeviceConnected)
        }
        XCTAssertThrowsError(try unsupportedOnly.deviceStatus()) { error in
            XCTAssertEqual(error as? LocalDeviceQueryError, .noDeviceConnected)
        }
    }

    func testDeviceInfoIPadTargetIsReportedWithItsOwnClassForDefaultAndExplicitLookup() throws {
        let queries = LocalDeviceQueries(snapshot: try makeSnapshot([
            device("AAAA", name: "Pad", deviceClass: "iPad"),
        ]))
        let result = try queries.deviceInfo(
            canonicalUDID: CanonicalUDID(canonicalString: "AAAA")
        )
        XCTAssertEqual(result.canonicalUDID.rawValue, "AAAA")
        XCTAssertEqual(result.deviceClass, "iPad")
        XCTAssertEqual(result.name, "Pad")
        XCTAssertEqual(result.probeProvenance, .snapshot)

        let defaultHuman = try DeviceInfoCommand(
            queries: PulsePhoneDiscovery(fixture: queries)
        ).run(outputMode: .human)
        XCTAssertTrue(defaultHuman.contains("Class: iPad"))
        XCTAssertFalse(defaultHuman.contains("Class: iPhone"))

        let explicitHuman = try DeviceInfoCommand(
            queries: PulsePhoneDiscovery(fixture: queries)
        ).run(
            canonicalUDID: CanonicalUDID(canonicalString: "AAAA"),
            outputMode: .human
        )
        XCTAssertTrue(explicitHuman.contains("Class: iPad"))
        XCTAssertFalse(explicitHuman.contains("Class: iPhone"))
    }

    func testDevicesListsIPadByDeviceClassWithoutASupportedField() throws {
        let queries = LocalDeviceQueries(snapshot: try makeSnapshot([
            device("AAAA", name: "Pad", deviceClass: "iPad"),
            device("BBBB", name: "Phone"),
        ]))
        let result = try queries.devices()
        XCTAssertEqual(result.devices.map(\.deviceClass), ["iPad", "iPhone"])

        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(
                with: Data(try DevicesCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .json).utf8)
            ) as? [String: Any]
        )
        let rows = try XCTUnwrap(object["devices"] as? [[String: Any]])
        XCTAssertEqual(rows.map { $0["deviceClass"] as? String }, ["iPad", "iPhone"])
        for row in rows {
            XCTAssertEqual(
                Set(row.keys),
                ["canonicalUDID", "deviceClass", "name", "osBuild", "osVersion"]
            )
        }
        XCTAssertEqual(
            try DevicesCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .human),
            "UDID\tNAME\tCLASS\tOS\tBUILD\n" +
                "AAAA\tPad\tiPad\t17.0\t21A000\n" +
                "BBBB\tPhone\tiPhone\t17.0\t21A000"
        )
    }

    func testDiscoveryBackedInfoReportsFactsProbeProvenance() throws {
        let provider = RecordingFactsProvider(
            rawDevices: [raw(1, "AAAA")],
            results: [1: facts(udid: "AAAA")]
        )
        let result = try LocalDeviceQueries(
            discovery: USBDeviceDiscovery(factsProvider: provider)
        ).deviceInfo()
        XCTAssertEqual(result.probeProvenance, .factsProbe)
    }

    func testExplicitInfoProbesOnlyRequestedDevice() throws {
        let provider = RecordingFactsProvider(
            rawDevices: [raw(1, "AAAA"), raw(2, "BBBB")],
            outcomes: [
                1: .failure(.unexpectedProbe),
                2: .success(facts(udid: "BBBB", name: "Chosen")),
            ]
        )
        let result = try LocalDeviceQueries(
            discovery: USBDeviceDiscovery(factsProvider: provider)
        ).deviceInfo(canonicalUDID: try CanonicalUDID(canonicalString: "BBBB"))

        XCTAssertEqual(result.name, "Chosen")
        XCTAssertEqual(provider.probedDeviceIDs, [2])
    }

    func testExplicitStatusProbesOnlyRequestedDevice() throws {
        let provider = RecordingFactsProvider(
            rawDevices: [raw(1, "AAAA"), raw(2, "BBBB")],
            outcomes: [
                1: .failure(.unexpectedProbe),
                2: .success(facts(udid: "BBBB", name: "Chosen")),
            ]
        )
        let result = try LocalDeviceQueries(
            discovery: USBDeviceDiscovery(factsProvider: provider)
        ).deviceStatus(canonicalUDID: try CanonicalUDID(canonicalString: "BBBB"))

        XCTAssertEqual(result.canonicalUDID.rawValue, "BBBB")
        XCTAssertEqual(provider.probedDeviceIDs, [2])
    }

    func testStatusConditionProjectionDoesNotConsultRuntime() throws {
        let cases: [(LocalDeviceCondition, DeviceStatusCondition)] = [
            (.init(connected: false, locked: false, trusted: false), .disconnected),
            (.init(connected: true, locked: true, trusted: true), .locked),
            (.init(connected: true, locked: false, trusted: false), .unknown),
            (.init(connected: true, locked: false, trusted: true), .available),
        ]
        for (index, item) in cases.enumerated() {
            let snapshot = try makeSnapshot([
                device("AAAA", condition: item.0),
            ])
            let result = try LocalDeviceQueries(snapshot: snapshot).deviceStatus()
            XCTAssertEqual(result.condition, item.1, "case \(index)")
        }
    }

    func testMissingNameIsOmittedFromJSONAndShownAsUnknownToHumans() throws {
        let queries = LocalDeviceQueries(
            snapshot: try makeSnapshot([device("AAAA", name: "")])
        )
        let json = try DeviceInfoCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .json)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        XCTAssertNil(object["name"])
        XCTAssertEqual(Set(object.keys), [
            "canonicalUDID", "deviceClass", "osBuild", "osVersion",
            "probeProvenance",
        ])

        let human = try DeviceInfoCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .human)
        XCTAssertTrue(human.contains("Name: unknown"))
    }

    func testDevicesCommandRendersSchemaShapedJSONAndStableHumanRows() throws {
        let queries = LocalDeviceQueries(
            snapshot: try makeSnapshot([
                device("AAAA", name: "Alpha"),
                device("BBBB", name: ""),
            ])
        )
        let command = DevicesCommand(queries: PulsePhoneDiscovery(fixture: queries))
        let json = try command.run(outputMode: .json)
        let object = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        )
        XCTAssertEqual(object["truncated"] as? Bool, false)
        XCTAssertEqual((object["devices"] as? [Any])?.count, 2)

        XCTAssertEqual(
            try command.run(outputMode: .human),
            "UDID\tNAME\tCLASS\tOS\tBUILD\n" +
                "AAAA\tAlpha\tiPhone\t17.0\t21A000\n" +
                "BBBB\tunknown\tiPhone\t17.0\t21A000"
        )
    }

    func testStatusCommandRendersOnlyConciseIdentityAndCondition() throws {
        let queries = LocalDeviceQueries(
            snapshot: try makeSnapshot([
                device(
                    "AAAA",
                    name: "Alpha",
                    condition: .init(connected: true, locked: true, trusted: true)
                ),
            ])
        )
        let json = try DeviceStatusCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .json)
        XCTAssertEqual(
            json,
            #"{"canonicalUDID":"AAAA","condition":"locked","name":"Alpha"}"#
        )
        XCTAssertEqual(
            try DeviceStatusCommand(queries: PulsePhoneDiscovery(fixture: queries)).run(outputMode: .human),
            "UDID: AAAA\nName: Alpha\nCondition: locked"
        )
    }

    func testTargetErrorsRemainTyped() throws {
        let empty = LocalDeviceQueries(snapshot: try makeSnapshot([]))
        XCTAssertThrowsError(try empty.deviceInfo()) { error in
            XCTAssertEqual(error as? LocalDeviceQueryError, .noDeviceConnected)
        }

        let requested = try CanonicalUDID(canonicalString: "BBBB")
        let queries = LocalDeviceQueries(
            snapshot: try makeSnapshot([device("AAAA")])
        )
        XCTAssertThrowsError(
            try queries.deviceStatus(canonicalUDID: requested)
        ) { error in
            XCTAssertEqual(error as? LocalDeviceQueryError, .deviceNotFound(requested))
        }
    }

    func testOversizedRequiredFactFailsInsteadOfProducingInvalidSchema() throws {
        let queries = LocalDeviceQueries(
            snapshot: try makeSnapshot([
                device("AAAA", osBuild: String(repeating: "A", count: 65)),
            ])
        )
        XCTAssertThrowsError(try queries.devices()) { error in
            XCTAssertEqual(
                error as? LocalDeviceQueryError,
                .invalidProjection(field: "osBuild")
            )
        }
    }

    private func raw(
        _ id: UInt64,
        _ udid: String,
        transport: FactsProbeTransport = .usb
    ) -> RawDiscoveredDevice {
        RawDiscoveredDevice(
            deviceID: id,
            rawTransportUDID: udid,
            transport: transport
        )
    }

    private func facts(
        udid: String,
        name: String = "Phone",
        deviceClass: String = "iPhone",
        osVersion: String = "17.0",
        osBuild: String = "21A000",
        condition: LocalDeviceCondition = .init(
            connected: true,
            locked: false,
            trusted: true
        )
    ) -> LocalDeviceFactsResult {
        LocalDeviceFactsResult(
            facts: LocalDeviceFacts(
                buildVersion: osBuild,
                deviceClass: deviceClass,
                deviceName: name,
                productType: "iPhone15,2",
                productVersion: osVersion,
                uniqueDeviceID: udid
            ),
            condition: condition,
            provenance: FactsProbeProvenance(
                autopair: false,
                mode: "directHelperFacts",
                queriedKeys: []
            )
        )
    }

    private func device(
        _ udid: String,
        name: String = "Phone",
        deviceClass: String = "iPhone",
        osVersion: String = "17.0",
        osBuild: String = "21A000",
        condition: LocalDeviceCondition = .init(
            connected: true,
            locked: false,
            trusted: true
        )
    ) throws -> USBDiscoveredDevice {
        let result = facts(
            udid: udid,
            name: name,
            deviceClass: deviceClass,
            osVersion: osVersion,
            osBuild: osBuild,
            condition: condition
        )
        return USBDiscoveredDevice(
            deviceID: 1,
            rawTransportUDID: udid,
            canonicalUDID: try CanonicalUDID(rawTransportUDID: udid),
            facts: result.facts,
            condition: result.condition
        )
    }

    private func makeSnapshot(
        _ devices: [USBDiscoveredDevice]
    ) throws -> USBDiscoverySnapshot {
        USBDiscoverySnapshot(
            observedAtMonotonicNanoseconds: 1,
            devices: devices
        )
    }
}

private final class RecordingFactsProvider: LocalDeviceFactsProviding,
    @unchecked Sendable
{
    private let rawDevices: [RawDiscoveredDevice]
    private let outcomes: [UInt64: Result<LocalDeviceFactsResult, RecordingFactsProviderError>]
    private(set) var probedDeviceIDs = [UInt64]()

    init(
        rawDevices: [RawDiscoveredDevice],
        results: [UInt64: LocalDeviceFactsResult]
    ) {
        self.rawDevices = rawDevices
        self.outcomes = results.mapValues(Result.success)
    }

    init(
        rawDevices: [RawDiscoveredDevice],
        outcomes: [UInt64: Result<LocalDeviceFactsResult, RecordingFactsProviderError>]
    ) {
        self.rawDevices = rawDevices
        self.outcomes = outcomes
    }

    func enumerate() throws -> RawDiscoverySnapshot {
        RawDiscoverySnapshot(
            observedAtMonotonicNanoseconds: 1,
            devices: rawDevices
        )
    }

    func probe(
        deviceID: UInt64,
        rawTransportUDID: String
    ) throws -> LocalDeviceFactsResult {
        probedDeviceIDs.append(deviceID)
        return try XCTUnwrap(outcomes[deviceID]).get()
    }
}

private enum RecordingFactsProviderError: Error {
    case unexpectedProbe
}
