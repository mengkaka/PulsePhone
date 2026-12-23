import Foundation
import PulsePhoneClientCore
import PulsePhoneCommandPlanner
import PulsePhoneHostPaths
import PulsePhoneSharedDefinitions
import PulsePhoneWire

public enum PulsePhoneSDKError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidAppPath
    case appNotFound(String)
    case incompatibleApp(identifier: String?, version: String?)
    case missingRuntime
    case missingDirectHelper
    case deviceNotFound(String)
    case invalidUDID
    case operationFailed(code: String, message: String?)
    case outcomeUnknown(commandID: String, commitState: String)
    case cancelled(commandID: String)
    case timedOut(commandID: String)
    case targetMismatch
    case runtimeUnavailable
    case internalFailure(String)

    public var code: String {
        switch self {
        case .invalidAppPath: "invalidAppPath"
        case .appNotFound: "appNotFound"
        case .incompatibleApp: "incompatibleApp"
        case .missingRuntime: "missingRuntime"
        case .missingDirectHelper: "missingDirectHelper"
        case .deviceNotFound: "deviceNotFound"
        case .invalidUDID: "invalidUDID"
        case .operationFailed: "operationFailed"
        case .outcomeUnknown: "outcomeUnknown"
        case .cancelled: "cancelled"
        case .timedOut: "timedOut"
        case .targetMismatch: "targetMismatch"
        case .runtimeUnavailable: "runtimeUnavailable"
        case .internalFailure: "internalFailure"
        }
    }

    public var description: String {
        switch self {
        case .invalidAppPath: "PulsePhone.app path is not a canonical supported bundle"
        case .appNotFound(let path): "PulsePhone.app was not found at \(path)"
        case .incompatibleApp(let identifier, let version):
            "Unsupported PulsePhone.app (bundle=\(identifier ?? "unknown"), version=\(version ?? "unknown"))"
        case .missingRuntime: "PulsePhoneRuntime is missing or not executable"
        case .missingDirectHelper: "PulsePhoneDirectHelper is missing or not executable"
        case .deviceNotFound(let udid): "Device not found: \(udid)"
        case .invalidUDID: "Invalid device UDID"
        case .operationFailed(let code, let message): message ?? code
        case .outcomeUnknown(let commandID, _): "Outcome unknown for \(commandID)"
        case .cancelled(let commandID): "Cancelled: \(commandID)"
        case .timedOut(let commandID): "Timed out: \(commandID)"
        case .targetMismatch: "Runtime target mismatch"
        case .runtimeUnavailable: "PulsePhone Runtime is unavailable"
        case .internalFailure(let message): message
        }
    }
}

public struct PulsePhoneAppIdentity: Codable, Equatable, Sendable {
    public let bundlePath: String
    public let bundleIdentifier: String
    public let shortVersion: String
    public let build: String
    public let runtimeCompatibilityID: String
    public let executionCatalogHash: String

    public init(
        bundlePath: String,
        bundleIdentifier: String,
        shortVersion: String,
        build: String,
        runtimeCompatibilityID: String,
        executionCatalogHash: String
    ) {
        self.bundlePath = bundlePath
        self.bundleIdentifier = bundleIdentifier
        self.shortVersion = shortVersion
        self.build = build
        self.runtimeCompatibilityID = runtimeCompatibilityID
        self.executionCatalogHash = executionCatalogHash
    }
}

public struct PulsePhoneDeviceInfo: Codable, Equatable, Sendable {
    public let udid: String
    public let deviceClass: String
    public let name: String?
    public let osBuild: String
    public let osVersion: String
    public let probeProvenance: String
}

public struct PulsePhoneDeviceStatus: Codable, Equatable, Sendable {
    public let udid: String
    public let condition: String
    public let name: String?
}

public struct PulsePhoneAppInfo: Codable, Equatable, Sendable {
    public let bundleID: String
    public let displayName: String?
    public let version: String?
    public let applicationType: String
}

public struct PulsePhoneSessionAttachment: Codable, Equatable, Sendable {
    public let liveOwnerID: String
    public let subscriptionID: String
    public let connectionEpoch: UInt64
    public let stateRevision: UInt64
}

public struct PulsePhoneScreenshot: Sendable, Equatable {
    public let pngData: Data
    public let sha256: String
    public let source: String
    public let connectionEpoch: UInt64?

    public init(pngData: Data, sha256: String, source: String, connectionEpoch: UInt64?) {
        self.pngData = pngData
        self.sha256 = sha256
        self.source = source
        self.connectionEpoch = connectionEpoch
    }
}

public struct PulsePhoneOperationResult: Codable, Equatable, Sendable {
    public let commandID: String
    public let disposition: String
    public let commitState: String

    public init(commandID: String, disposition: String = "acknowledged", commitState: String = "committed") {
        self.commandID = commandID
        self.disposition = disposition
        self.commitState = commitState
    }
}

public struct PulsePhoneProgress: Equatable, Sendable {
    public let phase: String
    public let fraction: Double?
    public let message: String?

    public init(phase: String, fraction: Double? = nil, message: String? = nil) {
        self.phase = phase
        self.fraction = fraction
        self.message = message
    }
}

public struct PulsePhone: Sendable {
    private let appPath: CanonicalAppPath
    private let identityValue: PulsePhoneAppIdentity
    private let client: RuntimeClient
    private let queries: LocalDeviceQueries

    /// Bind the SDK to one explicit installed PulsePhone.app. No process or
    /// PATH discovery is performed, which prevents an external host from
    /// silently controlling an unrelated installation.
    public init(appPath path: String) throws {
        let binding = try Self.bind(path: path)
        self.appPath = binding.appPath
        self.identityValue = binding.identity
        self.client = try RuntimeClient.forInstalledApp(
            at: binding.appPath,
            role: .cli,
            clientBuildID: "pulsephone.sdk.v1"
        )
        let helper = BundledHelperExecutableSet(resourcesURL: binding.appPath.resourcesURL).directExecutableURL
        guard Self.isExecutableRegularFile(helper) else {
            throw PulsePhoneSDKError.missingDirectHelper
        }
        self.queries = LocalDeviceQueries(
            discovery: USBDeviceDiscovery(
                factsProvider: LocalDeviceFactsProbe(executablePath: helper.path)
            )
        )
    }

    public init(appURL: URL) throws {
        try self.init(appPath: appURL.path)
    }

    public var identity: PulsePhoneAppIdentity { identityValue }

    public func devices() async throws -> [PulsePhoneDeviceInfo] {
        try Task.checkCancellation()
        do {
            return try queries.devices().devices.map(Self.mapDevice)
        } catch {
            throw Self.map(error)
        }
    }

    public func device(udid: String) async throws -> PulsePhoneDevice {
        try Task.checkCancellation()
        let canonical = try Self.canonicalUDID(udid)
        do {
            _ = try queries.deviceInfo(canonicalUDID: canonical)
        } catch {
            throw Self.map(error)
        }
        return PulsePhoneDevice(udid: canonical, client: client, queries: queries)
    }

    public func deviceInfo(udid: String) async throws -> PulsePhoneDeviceInfo {
        let target = try await device(udid: udid)
        return try await target.info()
    }

    public func deviceStatus(udid: String) async throws -> PulsePhoneDeviceStatus {
        let target = try await device(udid: udid)
        return try await target.status()
    }

    private struct Binding {
        let appPath: CanonicalAppPath
        let identity: PulsePhoneAppIdentity
    }

    private static func bind(path: String) throws -> Binding {
        guard path.hasPrefix("/"), !path.contains("\0") else {
            throw PulsePhoneSDKError.invalidAppPath
        }
        let url = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PulsePhoneSDKError.appNotFound(path)
        }
        let bundleURL = url.pathExtension == "app" ? url : url.deletingLastPathComponent()
        guard bundleURL.pathExtension == "app", bundleURL.lastPathComponent == "PulsePhone.app" else {
            throw PulsePhoneSDKError.invalidAppPath
        }
        let executable = bundleURL.appendingPathComponent("Contents/MacOS/PulsePhone")
        let runtime = bundleURL.appendingPathComponent("Contents/Helpers/PulsePhoneRuntime")
        guard isExecutableRegularFile(executable) else { throw PulsePhoneSDKError.invalidAppPath }
        guard isExecutableRegularFile(runtime) else { throw PulsePhoneSDKError.missingRuntime }
        guard let bundle = Bundle(url: bundleURL),
              let identifier = bundle.bundleIdentifier,
              let shortVersion = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
              let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
        else { throw PulsePhoneSDKError.incompatibleApp(identifier: nil, version: nil) }
        guard identifier == "com.pulsephone.PulsePhone" else {
            throw PulsePhoneSDKError.incompatibleApp(identifier: identifier, version: shortVersion)
        }
        let canonical = try CanonicalAppPath(canonicalBundlePath: bundleURL.path)
        return Binding(
            appPath: canonical,
            identity: PulsePhoneAppIdentity(
                bundlePath: canonical.bundlePath,
                bundleIdentifier: identifier,
                shortVersion: shortVersion,
                build: build,
                runtimeCompatibilityID: ProductionRuntimeContractIdentity.runtimeCompatibilityID,
                executionCatalogHash: ProductionRuntimeContractIdentity.executionCatalogHash
            )
        )
    }

    fileprivate static func isExecutableRegularFile(_ url: URL) -> Bool {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey, .isSymbolicLinkKey]),
              values.isRegularFile == true,
              values.isExecutable == true,
              values.isSymbolicLink != true
        else { return false }
        return true
    }

    fileprivate static func canonicalUDID(_ raw: String) throws -> CanonicalUDID {
        guard let value = try? CanonicalUDID(canonicalString: raw) else { throw PulsePhoneSDKError.invalidUDID }
        return value
    }

    fileprivate static func mapDevice(_ value: DeviceListItem) -> PulsePhoneDeviceInfo {
        PulsePhoneDeviceInfo(udid: value.canonicalUDID.rawValue, deviceClass: value.deviceClass, name: value.name, osBuild: value.osBuild, osVersion: value.osVersion, probeProvenance: "factsProbe")
    }

    fileprivate static func mapInfo(_ value: DeviceInfoResult) -> PulsePhoneDeviceInfo {
        PulsePhoneDeviceInfo(udid: value.canonicalUDID.rawValue, deviceClass: value.deviceClass, name: value.name, osBuild: value.osBuild, osVersion: value.osVersion, probeProvenance: value.probeProvenance.rawValue)
    }

    fileprivate static func map(_ error: Error) -> PulsePhoneSDKError {
        if let error = error as? PulsePhoneSDKError { return error }
        if let error = error as? LocalDeviceQueryError {
            switch error {
            case .deviceNotFound(let udid): return .deviceNotFound(udid.rawValue)
            case .noDeviceConnected: return .deviceNotFound("none")
            case .invalidProjection(let field): return .internalFailure("invalid device field: \(field)")
            }
        }
        if let error = error as? RuntimeClientError {
            switch error {
            case .targetMismatch: return .targetMismatch
            case .socketUnavailable, .runtimeStopping: return .runtimeUnavailable
            default: return .internalFailure(String(describing: error))
            }
        }
        return .internalFailure(String(describing: error))
    }
}

public struct PulsePhoneDevice: Sendable {
    public let udid: String
    private let canonicalUDID: CanonicalUDID
    private let client: RuntimeClient
    private let queries: LocalDeviceQueries

    fileprivate init(udid: CanonicalUDID, client: RuntimeClient, queries: LocalDeviceQueries) {
        self.udid = udid.rawValue
        self.canonicalUDID = udid
        self.client = client
        self.queries = queries
    }

    public func info() async throws -> PulsePhoneDeviceInfo {
        do { return PulsePhone.mapInfo(try queries.deviceInfo(canonicalUDID: canonicalUDID)) }
        catch { throw PulsePhone.map(error) }
    }

    public func status() async throws -> PulsePhoneDeviceStatus {
        do {
            let value = try queries.deviceStatus(canonicalUDID: canonicalUDID)
            return PulsePhoneDeviceStatus(udid: value.canonicalUDID.rawValue, condition: value.condition.rawValue, name: value.name)
        } catch { throw PulsePhone.map(error) }
    }

    public func openSession() async throws -> PulsePhoneSession {
        try Task.checkCancellation()
        do {
            return PulsePhoneSession(
                session: try client.openLiveSession(
                    canonicalUDID: canonicalUDID,
                    activation: .ensureRunning
                )
            )
        } catch { throw PulsePhone.map(error) }
    }

    public func apps() async throws -> [PulsePhoneAppInfo] {
        let value = try await commandValue("app.list")
        guard let values = value["apps"]?.arrayValue else { return [] }
        return values.compactMap { item in
            guard let object = item.objectValue,
                  let bundleID = object["bundleID"]?.stringValue,
                  let applicationType = object["applicationType"]?.stringValue
            else { return nil }
            return PulsePhoneAppInfo(
                bundleID: bundleID,
                displayName: object["displayName"]?.stringValue,
                version: object["version"]?.stringValue,
                applicationType: applicationType
            )
        }
    }

    public func launch(bundleID: String, environment: [String: String] = [:]) async throws -> PulsePhoneOperationResult {
        guard !bundleID.isEmpty else { throw PulsePhoneSDKError.operationFailed(code: "invalidBundleID", message: nil) }
        var arguments = ["bundleID": bundleID]
        if !environment.isEmpty {
            let data = try JSONEncoder().encode(environment)
            arguments["environment"] = String(decoding: data, as: UTF8.self)
        }
        return try await submit("app.launch", arguments: arguments)
    }

    public func install(ipaAt path: String) async throws -> PulsePhoneOperationResult {
        guard path.hasPrefix("/"), !path.contains("\0") else { throw PulsePhoneSDKError.operationFailed(code: "invalidIPAPath", message: nil) }
        return try await submit("app.install", arguments: ["ipaPath": path])
    }

    public func uninstall(bundleID: String) async throws -> PulsePhoneOperationResult {
        guard !bundleID.isEmpty else { throw PulsePhoneSDKError.operationFailed(code: "invalidBundleID", message: nil) }
        return try await submit("app.uninstall", arguments: ["bundleID": bundleID])
    }

    public func home() async throws -> PulsePhoneOperationResult { try await submit("button.home") }
    public func lock() async throws -> PulsePhoneOperationResult { try await submit("button.lock") }
    public func volumeUp() async throws -> PulsePhoneOperationResult { try await submit("button.volumeUp") }
    public func volumeDown() async throws -> PulsePhoneOperationResult { try await submit("button.volumeDown") }
    public func mute() async throws -> PulsePhoneOperationResult { try await submit("button.mute") }

    public func tap(x: Double, y: Double) async throws -> PulsePhoneOperationResult {
        try await submit("touch.tap", arguments: ["point": "\(x),\(y)"])
    }

    public func swipe(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64) async throws -> PulsePhoneOperationResult {
        try await submit("touch.swipe", arguments: ["from": "\(fromX),\(fromY)", "to": "\(toX),\(toY)", "durationMs": String(durationMilliseconds)])
    }

    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64) async throws -> PulsePhoneOperationResult {
        try await submit("touch.drag", arguments: ["from": "\(fromX),\(fromY)", "to": "\(toX),\(toY)", "durationMs": String(durationMilliseconds)])
    }

    public func rotate(direction: String) async throws -> PulsePhoneOperationResult {
        try await submit("device.rotate", arguments: ["direction": direction])
    }

    public func type(_ text: String) async throws -> PulsePhoneOperationResult {
        try await submit("text.type", arguments: ["text": text])
    }

    public func prepare() async throws -> PulsePhoneOperationResult {
        try await submit("device.prepare", arguments: [:], operation: .runtimePrepareCapabilities)
    }

    public func screenshot() async throws -> PulsePhoneScreenshot {
        try Task.checkCancellation()
        do {
            let actionID = CanonicalUUID(value: UUID())
            let response = try client.requestScreenshot(
                canonicalUDID: canonicalUDID,
                body: try object([
                    ("actionID", .string(actionID.canonicalString)),
                    ("canonicalUDID", .string(canonicalUDID.rawValue)),
                    ("commandID", .string("screenshot.cli")),
                    ("normalizedArguments", .object(try object([]))),
                ]),
                activation: .ensureRunning,
                requestID: CanonicalUUID(value: UUID())
            )
            guard let artifact = response.artifact else { throw PulsePhoneSDKError.operationFailed(code: response.result["error"]?.objectValue?["code"]?.stringValue ?? "missingArtifact", message: nil) }
            return PulsePhoneScreenshot(pngData: Data(artifact.bytes), sha256: StableBytes.sha256Hex(artifact.bytes), source: "device", connectionEpoch: nil)
        } catch { throw PulsePhone.map(error) }
    }

    private func commandValue(_ commandID: String, arguments: [String: String] = [:]) async throws -> RepositoryJSONObject {
        try Task.checkCancellation()
        do {
            let actionID = CanonicalUUID(value: UUID())
            let requestID = CanonicalUUID(value: UUID())
            let body = try object([
                ("actionID", .string(actionID.canonicalString)),
                ("canonicalUDID", .string(canonicalUDID.rawValue)),
                ("commandID", .string(commandID)),
                ("normalizedArguments", .object(try object(arguments.map { ($0.key, .string($0.value)) }))),
            ])
            let response = try client.request(
                operation: .commandSubmit,
                canonicalUDID: canonicalUDID,
                body: body,
                activation: .ensureRunning,
                requestID: requestID,
                timeoutSeconds: RuntimeClient.commandRequestTimeoutSeconds(commandID)
            ).result
            guard response["outcome"]?.stringValue == StandardOutcome.succeeded.rawValue,
                  let value = response["value"]?.objectValue
            else {
                let code = response["error"]?.objectValue?["code"]?.stringValue ?? "runtimeFailed"
                throw PulsePhoneSDKError.operationFailed(code: code, message: nil)
            }
            return value
        } catch { throw PulsePhone.map(error) }
    }

    private func submit(_ commandID: String, arguments: [String: String] = [:], operation: RuntimeOperationID = .commandSubmit) async throws -> PulsePhoneOperationResult {
        try Task.checkCancellation()
        let actionID = CanonicalUUID(value: UUID())
        let requestID = CanonicalUUID(value: UUID())
        do {
            if operation == .runtimePrepareCapabilities {
                let response = try client.request(operation: operation, canonicalUDID: canonicalUDID, body: try object([("canonicalUDID", .string(canonicalUDID.rawValue)), ("mode", .string("waitForTerminal"))]), activation: .ensureRunning, requestID: requestID, timeoutSeconds: nil)
                return try result(response.result, commandID: commandID)
            }
            let submitter = CommandSubmitter(runtime: ProductionCommandSubmissionRuntime(client: client, canonicalUDID: canonicalUDID))
            let intent = try CommandSubmissionIntent(requestID: requestID, actionID: actionID, canonicalUDID: canonicalUDID, commandID: commandID, rawArguments: arguments)
            let receipt = try submitter.submit(intent)
            guard receipt.terminal.outcome == .succeeded else {
                if receipt.terminal.outcome == .outcomeUnknown { throw PulsePhoneSDKError.outcomeUnknown(commandID: commandID, commitState: receipt.terminal.commitState.rawValue) }
                throw PulsePhoneSDKError.operationFailed(code: receipt.terminal.errorCode ?? "runtimeFailed", message: nil)
            }
            return PulsePhoneOperationResult(commandID: commandID, commitState: receipt.terminal.commitState.rawValue)
        } catch { throw PulsePhone.map(error) }
    }

    private func result(_ value: RepositoryJSONObject, commandID: String) throws -> PulsePhoneOperationResult {
        guard value["outcome"]?.stringValue == StandardOutcome.succeeded.rawValue else {
            let code = value["error"]?.objectValue?["code"]?.stringValue ?? "runtimeFailed"
            throw PulsePhoneSDKError.operationFailed(code: code, message: nil)
        }
        return PulsePhoneOperationResult(commandID: commandID, commitState: value["commitState"]?.stringValue ?? "committed")
    }

    private func object(_ members: [(String, RepositoryJSONValue)]) throws -> RepositoryJSONObject {
        try RepositoryJSONObject(members: members.map { RepositoryJSONMember(key: $0.0, value: $0.1) })
    }
}

/// Product-only SPI used by the bundled CLI and GUI adapters. It centralizes
/// app binding and Runtime client construction without making Runtime/Wire
/// types part of the supported public SDK surface.
@_spi(PulsePhoneProduct)
public enum PulsePhoneSDKProductBridge {
    public static func currentAppPath() throws -> CanonicalAppPath {
        try CanonicalAppPath.resolveCurrentExecutable()
    }

    public static func runtimeClient(role: RuntimeClientRole) throws -> RuntimeClient {
        let appPath = try currentAppPath()
        return try RuntimeClient.forInstalledApp(
            at: appPath,
            role: role,
            clientBuildID: "pulsephone.product.v1"
        )
    }

    public static func request(
        role: RuntimeClientRole,
        operation: RuntimeOperationID,
        target: CanonicalUDID,
        body: RepositoryJSONObject,
        activation: RuntimeClientActivation,
        requestID: CanonicalUUID,
        timeoutSeconds: Int?,
        onPreparationProgress: @escaping RuntimeClientPreparationProgressHandler
    ) throws -> RepositoryJSONObject {
        try runtimeClient(role: role).request(
            operation: operation,
            canonicalUDID: target,
            body: body,
            activation: activation,
            requestID: requestID,
            timeoutSeconds: timeoutSeconds,
            onPreparationProgress: onPreparationProgress
        ).result
    }

    public static func requestScreenshot(
        role: RuntimeClientRole,
        target: CanonicalUDID,
        body: RepositoryJSONObject,
        activation: RuntimeClientActivation,
        requestID: CanonicalUUID,
        timeoutSeconds: Int,
        onPreparationProgress: @escaping RuntimeClientPreparationProgressHandler
    ) throws -> RuntimeClientScreenshotResponse {
        try runtimeClient(role: role).requestScreenshot(
            canonicalUDID: target,
            body: body,
            activation: activation,
            requestID: requestID,
            timeoutSeconds: timeoutSeconds,
            onPreparationProgress: onPreparationProgress
        )
    }

    public static func requestElementSnapshot(
        role: RuntimeClientRole,
        target: CanonicalUDID,
        body: RepositoryJSONObject,
        activation: RuntimeClientActivation,
        requestID: CanonicalUUID,
        expectsAnnotation: Bool,
        interruption: RuntimeClientElementSnapshotInterruption,
        timeoutSeconds: Int,
        onPreparationProgress: @escaping RuntimeClientPreparationProgressHandler
    ) throws -> RuntimeClientElementSnapshotResponse {
        try runtimeClient(role: role).requestElementSnapshot(
            canonicalUDID: target,
            body: body,
            activation: activation,
            requestID: requestID,
            expectsAnnotation: expectsAnnotation,
            interruption: interruption,
            timeoutSeconds: timeoutSeconds,
            onPreparationProgress: onPreparationProgress
        )
    }

    public static func openLiveSession(
        role: RuntimeClientRole,
        target: CanonicalUDID,
        activation: RuntimeClientActivation
    ) throws -> ProductionRuntimeLiveSession {
        try runtimeClient(role: role).openLiveSession(
            canonicalUDID: target,
            activation: activation
        )
    }

    public static func localDeviceQueries() throws -> LocalDeviceQueries {
        let appPath = try currentAppPath()
        let helper = BundledHelperExecutableSet(resourcesURL: appPath.resourcesURL).directExecutableURL
        guard PulsePhone.isExecutableRegularFile(helper) else {
            throw PulsePhoneSDKError.missingDirectHelper
        }
        return LocalDeviceQueries(
            discovery: USBDeviceDiscovery(
                factsProvider: LocalDeviceFactsProbe(executablePath: helper.path)
            )
        )
    }

    public static func localDeviceDiscovery() throws -> USBDeviceDiscovery {
        let appPath = try currentAppPath()
        let helper = BundledHelperExecutableSet(resourcesURL: appPath.resourcesURL).directExecutableURL
        guard PulsePhone.isExecutableRegularFile(helper) else {
            throw PulsePhoneSDKError.missingDirectHelper
        }
        return USBDeviceDiscovery(
            factsProvider: LocalDeviceFactsProbe(executablePath: helper.path)
        )
    }
}

public final class PulsePhoneSession: @unchecked Sendable {
    private let session: ProductionRuntimeLiveSession

    fileprivate init(session: ProductionRuntimeLiveSession) {
        self.session = session
    }

    public func attach() throws -> PulsePhoneSessionAttachment {
        do {
            let value = try session.attach()
            return PulsePhoneSessionAttachment(
                liveOwnerID: value.liveOwnerID.canonicalString,
                subscriptionID: value.subscriptionID.canonicalString,
                connectionEpoch: value.connectionEpoch,
                stateRevision: value.stateRevision
            )
        } catch { throw PulsePhone.map(error) }
    }

    public func submit(commandID: String, arguments: [String: String] = [:]) throws -> PulsePhoneOperationResult {
        do {
            let response = try session.submit(
                commandID: commandID,
                rawArguments: arguments,
                actionID: CanonicalUUID(value: UUID())
            )
            guard response["outcome"]?.stringValue == StandardOutcome.succeeded.rawValue else {
                let code = response["error"]?.objectValue?["code"]?.stringValue ?? "runtimeFailed"
                throw PulsePhoneSDKError.operationFailed(code: code, message: nil)
            }
            return PulsePhoneOperationResult(commandID: commandID, commitState: response["commitState"]?.stringValue ?? "committed")
        } catch { throw PulsePhone.map(error) }
    }

    public func close() throws {
        do { try session.close() }
        catch { throw PulsePhone.map(error) }
    }
}
