import Foundation
import PulsePhoneClientCore
import PulsePhoneCommandPlanner
import PulsePhoneHostPaths
import PulsePhoneSharedDefinitions
import PulsePhoneWire

public enum PulsePhoneError: Error, Equatable, Sendable, CustomStringConvertible {
    case invalidAppPath
    case appNotFound(String)
    case incompatibleApp(identifier: String?, version: String?)
    case missingRuntime
    case missingDirectHelper
    case deviceNotFound(String)
    case invalidUDID
    case notCommitted(code: String)
    case partial(code: String, commitState: String)
    case operationFailed(code: String, message: String?)
    case outcomeUnknown(commandID: String, commitState: String)
    case cancelled(commandID: String)
    case timedOut(commandID: String)
    case targetMismatch
    case incompatibleRuntime
    case transportFailure
    case protocolViolation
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
        case .notCommitted(let code), .partial(let code, _), .operationFailed(let code, _): code
        case .outcomeUnknown: "outcomeUnknown"
        case .cancelled: "cancelled"
        case .timedOut: "timedOut"
        case .targetMismatch: "targetMismatch"
        case .incompatibleRuntime: "incompatibleRuntime"
        case .transportFailure: "transportFailure"
        case .protocolViolation: "protocolViolation"
        case .runtimeUnavailable: "runtimeUnavailable"
        case .internalFailure: "internalFailure"
        }
    }

    /// Conservative: a lost response or cancelled wait never authorizes replay.
    public var runtimeMayContinue: Bool {
        switch self {
        case .outcomeUnknown, .cancelled, .timedOut, .transportFailure, .protocolViolation: return true
        default:
            let policy = GeneratedStandardErrorRegistry.descriptors.first { $0.code.rawValue == code }?.clientContinuationProjectionPolicy
            return policy == "runtimeMayContinue" || policy == "runtimeStateUnknown"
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
        case .notCommitted(let code): "Not committed: \(code)"
        case .partial(let code, _): "Partial result: \(code)"
        case .operationFailed(let code, let message): message ?? code
        case .outcomeUnknown(let commandID, _): "Outcome unknown for \(commandID)"
        case .cancelled(let commandID): "Wait cancelled: \(commandID)"
        case .timedOut(let commandID): "Timed out: \(commandID)"
        case .targetMismatch: "Runtime target mismatch"
        case .incompatibleRuntime: "PulsePhone Runtime is incompatible with this SDK"
        case .transportFailure: "PulsePhone Runtime transport failed"
        case .protocolViolation: "PulsePhone Runtime returned an invalid response"
        case .runtimeUnavailable: "PulsePhone Runtime is unavailable"
        case .internalFailure(let message): message
        }
    }
}

/// Compatibility alias retained for consumers of the initial SDK preview.
public typealias PulsePhoneSDKError = PulsePhoneError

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

public enum PulsePhoneElementSnapshotFormat: String, Sendable {
    /// The structured element tree without an annotation image.
    case json
    /// The structured element tree plus the PNG annotation artifact.
    case png
}

public enum PulsePhoneRotationDirection: String, Sendable {
    case left
    case right
}

public struct PulsePhoneElementSnapshot: Sendable, Equatable {
    /// The canonical JSON bytes for the element snapshot value.
    public let jsonData: Data
    public let captureSHA256: String
    public let pixelWidth: UInt64
    public let pixelHeight: UInt64
    public let snapshotGeneration: UInt64
    public let annotationPNGData: Data?
    public let annotationSHA256: String?

    public init(
        jsonData: Data,
        captureSHA256: String,
        pixelWidth: UInt64,
        pixelHeight: UInt64,
        snapshotGeneration: UInt64,
        annotationPNGData: Data? = nil,
        annotationSHA256: String? = nil
    ) {
        self.jsonData = jsonData
        self.captureSHA256 = captureSHA256
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
        self.snapshotGeneration = snapshotGeneration
        self.annotationPNGData = annotationPNGData
        self.annotationSHA256 = annotationSHA256
    }
}

public struct PulsePhoneScreenshot: Sendable, Equatable {
    public let pngData: Data
    public let format: String
    public let sha256: String
    public let source: String
    public let connectionEpoch: UInt64?

    public init(
        pngData: Data,
        sha256: String,
        source: String,
        connectionEpoch: UInt64?,
        format: String = "png"
    ) {
        self.pngData = pngData
        self.format = format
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
    private let installation: InstalledApplication
    let client: RuntimeClient
    package let queries: PulsePhoneDiscovery

    /// Bind the SDK to one explicit installed PulsePhone.app. No process or
    /// PATH discovery is performed, which prevents an external host from
    /// silently controlling an unrelated installation.
    public init(appPath path: String) throws {
        try self.init(path: path, role: .cli)
    }

    init(path: String, role: RuntimeClientRole) throws {
        let binding = try Self.bind(path: path)
        self.appPath = binding.appPath
        self.identityValue = binding.identity
        let installation = try InstalledApplication(binding.appPath)
        self.installation = installation
        self.client = try RuntimeClient.forInstalledApp(
            at: binding.appPath,
            role: role,
            clientBuildID: "pulsephone.sdk.v1",
            validateInstallation: { try installation.validate() }
        )
        let helper = BundledHelperExecutableSet(resourcesURL: binding.appPath.resourcesURL).directExecutableURL
        self.queries = PulsePhoneDiscovery(
            installation: installation, discovery: USBDeviceDiscovery(
                factsProvider: LocalDeviceFactsProbe(executablePath: helper.path)
            )
        )
    }

    // Only the app's own adapters can reuse the immutable, process-local
    // binding. Operations still recheck the selected files and socket peer.
    private static let guiBinding = Result { try Self(path: CanonicalAppPath.resolveCurrentExecutable().bundlePath, role: .gui) }
    private static let cliBinding = Result { try Self(path: CanonicalAppPath.resolveCurrentExecutable().bundlePath, role: .cli) }
    package static func bundledGUI() throws -> Self { try guiBinding.get() }
    package static func bundledCLI() throws -> Self { try cliBinding.get() }

    package func boundDevice(_ target: CanonicalUDID, progress: (@Sendable (PulsePhoneProgress) -> Void)? = nil) -> PulsePhoneDevice {
        PulsePhoneDevice(udid: target, phone: self) { event in
            let fraction = event.fraction ?? {
                guard let completed = event.completedBytes, let total = event.totalBytes, total > 0 else { return nil }
                return Double(completed) / Double(total)
            }()
            progress?(PulsePhoneProgress(phase: event.phase.rawValue, fraction: fraction, message: event.preparationGroupID))
        }
    }

    public init(appURL: URL) throws {
        guard appURL.isFileURL else { throw PulsePhoneError.invalidAppPath }
        try self.init(appPath: appURL.path)
    }

    public var identity: PulsePhoneAppIdentity { identityValue }

    public func devices() async throws -> [PulsePhoneDeviceInfo] {
        try checkCancellation()
        do {
            return try queries.devices().devices.map(Self.mapDevice)
        } catch {
            throw Self.map(error)
        }
    }

    public func device(udid: String) async throws -> PulsePhoneDevice {
        try checkCancellation()
        let canonical = try Self.canonicalUDID(udid)
        do {
            _ = try queries.deviceInfo(canonicalUDID: canonical)
        } catch {
            throw Self.map(error)
        }
        return boundDevice(canonical)
    }

    public func deviceInfo(udid: String) async throws -> PulsePhoneDeviceInfo {
        try await boundDevice(Self.canonicalUDID(udid)).info()
    }

    public func deviceStatus(udid: String) async throws -> PulsePhoneDeviceStatus {
        try await boundDevice(Self.canonicalUDID(udid)).status()
    }

    private struct Binding {
        let appPath: CanonicalAppPath
        let identity: PulsePhoneAppIdentity
    }

    private static func bind(path: String) throws -> Binding {
        guard path.hasPrefix("/"), !path.contains("\0") else {
            throw PulsePhoneSDKError.invalidAppPath
        }
        // Match Runtime bootstrap and proc_pidpath. Foundation standardization
        // can turn /private/var back into /var, even after resolving symlinks.
        let system = POSIXHostPathSystem()
        guard let resolved = try? system.realPath(path) else {
            throw PulsePhoneSDKError.appNotFound(path)
        }
        let bundleURL = URL(fileURLWithPath: resolved, isDirectory: true)
        guard bundleURL.pathExtension == "app", bundleURL.lastPathComponent == "PulsePhone.app" else {
            throw PulsePhoneSDKError.invalidAppPath
        }
        let executable = bundleURL.appendingPathComponent("Contents/MacOS/PulsePhone")
        let runtime = bundleURL.appendingPathComponent("Contents/Helpers/PulsePhoneRuntime")
        guard (try? system.realPath(executable.path)) == executable.path, isExecutableRegularFile(executable) else { throw PulsePhoneSDKError.invalidAppPath }
        guard (try? system.realPath(runtime.path)) == runtime.path, isExecutableRegularFile(runtime) else { throw PulsePhoneSDKError.missingRuntime }
        let plist = bundleURL.appendingPathComponent("Contents/Info.plist")
        guard (try? system.realPath(plist.path)) == plist.path,
              let data = try? Data(contentsOf: plist),
              let fields = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              let identifier = fields["CFBundleIdentifier"] as? String,
              let shortVersion = fields["CFBundleShortVersionString"] as? String,
              let build = fields["CFBundleVersion"] as? String
        else { throw PulsePhoneError.incompatibleApp(identifier: nil, version: nil) }
        guard identifier == "com.pulsephone.PulsePhone", fields["CFBundleExecutable"] as? String == "PulsePhone",
              !shortVersion.isEmpty, !build.isEmpty else {
            throw PulsePhoneError.incompatibleApp(identifier: identifier, version: shortVersion)
        }
        guard let canonical = try? CanonicalAppPath(canonicalBundlePath: bundleURL.path) else {
            throw PulsePhoneError.invalidAppPath
        }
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

    static func isExecutableRegularFile(_ url: URL) -> Bool {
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

    static func map(_ error: Error) -> PulsePhoneSDKError {
        if let error = error as? PulsePhoneSDKError { return error }
        if let error = error as? LocalDeviceQueryError {
            switch error {
            case .deviceNotFound(let udid): return .deviceNotFound(udid.rawValue)
            case .noDeviceConnected: return .deviceNotFound("none")
            case .invalidProjection(let field): return .internalFailure("invalid device field: \(field)")
            }
        }
        switch error {
        case ProductionRuntimeLiveSessionError.operationFailed(let code),
             LocalDeviceFactsProbeError.remoteFailure(let code), RuntimeBootstrapCoordinatorError.runtimeFailed(let code):
            return .operationFailed(code: code, message: nil)
        case is RuntimeWireCodecError, is RepositoryCanonicalJSONError:
            return .protocolViolation
        case LiveAttachError.invalidConnectionEpoch, LiveAttachError.invalidStateRevision:
            // A zero epoch/revision cannot authorize input, even after a valid hello.
            return .protocolViolation
        case LocalDeviceFactsProbeError.workTimeout: return .timedOut(commandID: "device.info")
        case RuntimeBootstrapCoordinatorError.readinessTimeout: return .timedOut(commandID: "runtime.start")
        case is RuntimeBootstrapCoordinatorError: return .runtimeUnavailable
        case RuntimeClientError.transportFailure(let number) where number == EAGAIN || number == EWOULDBLOCK:
            return .timedOut(commandID: "operation")
        default: break
        }
        if let error = error as? RuntimeClientError {
            switch error {
            case .targetMismatch: return .targetMismatch
            case .incompatibleRuntime: return .incompatibleRuntime
            case .socketUnavailable, .runtimeStopping: return .runtimeUnavailable
            case .transportFailure, .closedBeforeResponse: return .transportFailure
            case .invalidResponse: return .protocolViolation
            case .interrupted: return .cancelled(commandID: "operation")
            default: return .internalFailure("Device operation failed")
            }
        }
        return .internalFailure("Device operation failed")
    }
}

func checkCancellation() throws {
    if Task.isCancelled { throw PulsePhoneError.cancelled(commandID: "operation") }
}

package struct PulsePhoneDiscovery: Sendable {
    private let queries: LocalDeviceQueries
    private let discovery: USBDeviceDiscovery?

    private let installation: InstalledApplication?

    init(installation: InstalledApplication, discovery: USBDeviceDiscovery) {
        self.installation = installation
        self.discovery = discovery
        self.queries = LocalDeviceQueries(discovery: discovery)
    }

    init(fixture: LocalDeviceQueries) {
        installation = nil
        queries = fixture
        discovery = nil
    }

    package func snapshot() throws -> USBDiscoverySnapshot {
        guard let discovery else { throw PulsePhoneError.runtimeUnavailable }
        try installation?.validate()
        return try discovery.discover()
    }

    package func devices() throws -> DeviceListResult {
        try installation?.validate()
        return try queries.devices()
    }
    package func deviceInfo(canonicalUDID: CanonicalUDID? = nil) throws -> DeviceInfoResult {
        try installation?.validate()
        return try queries.deviceInfo(canonicalUDID: canonicalUDID)
    }
    package func deviceStatus(canonicalUDID: CanonicalUDID? = nil) throws -> DeviceStatusResult {
        try installation?.validate()
        return try queries.deviceStatus(canonicalUDID: canonicalUDID)
    }
}

public struct PulsePhoneDevice: Sendable {
    public let udid: String
    let canonicalUDID: CanonicalUDID
    private let phone: PulsePhone?
    let progress: RuntimeClientPreparationProgressHandler?
    typealias Fixture = @Sendable (RuntimeOperationID, CanonicalUDID, RepositoryJSONObject, RuntimeClientActivation, CanonicalUUID) throws -> RepositoryJSONObject
    let fixture: Fixture?
    private var wait: RuntimeRequestWait?

    fileprivate init(udid: CanonicalUDID, phone: PulsePhone, progress: RuntimeClientPreparationProgressHandler?) {
        self.udid = udid.rawValue
        self.canonicalUDID = udid
        self.phone = phone
        self.progress = progress
        self.fixture = nil
    }

    init(testTarget: CanonicalUDID, fixture: @escaping Fixture) {
        udid = testTarget.rawValue
        canonicalUDID = testTarget
        self.fixture = fixture
        phone = nil
        progress = nil
    }

    var client: RuntimeClient {
        get throws {
            let client = try host.client
            return wait.map(client.interruptible) ?? client
        }
    }

    // Run blocking SDK requests off the cooperative executor. The interrupt
    // applies to this connection only, never to another host or session.
    func waiting<T: Sendable>(_ command: String, _ operation: @escaping @Sendable (Self) throws -> T) async throws -> T {
        let token = RuntimeRequestWait()
        return try await withTaskCancellationHandler {
            try checkCancellation()
            do {
                return try await withCheckedThrowingContinuation { continuation in
                    DispatchQueue.global(qos: .userInitiated).async {
                        var scoped = self
                        scoped.wait = token
                        continuation.resume(with: Result { try operation(scoped) })
                    }
                }
            } catch RuntimeClientError.interrupted {
                // The connection lease or pre-write gate was interrupted.
                // After the gate, shutdown surfaces as transport loss.
                throw PulsePhoneError.cancelled(commandID: command)
            }
        } onCancel: { token.interrupt() }
    }

    var host: PulsePhone {
        get throws {
            guard let phone else { throw PulsePhoneError.runtimeUnavailable }
            return phone
        }
    }

    private func observing(_ callback: (@Sendable (PulsePhoneProgress) -> Void)?) throws -> Self {
        try host.boundDevice(canonicalUDID, progress: callback)
    }

    public func info() async throws -> PulsePhoneDeviceInfo {
        try checkCancellation()
        do { return PulsePhone.mapInfo(try host.queries.deviceInfo(canonicalUDID: canonicalUDID)) }
        catch { throw PulsePhone.map(error) }
    }

    public func status() async throws -> PulsePhoneDeviceStatus {
        try checkCancellation()
        do {
            let value = try host.queries.deviceStatus(canonicalUDID: canonicalUDID)
            return PulsePhoneDeviceStatus(udid: value.canonicalUDID.rawValue, condition: value.condition.rawValue, name: value.name)
        } catch { throw PulsePhone.map(error) }
    }

    public func openSession() async throws -> PulsePhoneSession {
        try checkCancellation()
        do {
            return try liveSession()
        } catch { throw PulsePhone.map(error) }
    }

    public func apps() async throws -> [PulsePhoneAppInfo] {
        try checkCancellation()
        do {
            let response = try await waiting("app.list") { try $0.perform(DeviceAction(.list)) }
            _ = try Self.result(response, commandID: "app.list")
            guard let value = response["value"]?.objectValue, case .bool(false)? = value["truncated"],
                  let values = value["apps"]?.arrayValue else { throw PulsePhoneError.protocolViolation }
            return try values.map { item in
                guard let object = item.objectValue,
                      let bundleID = object["bundleID"]?.stringValue,
                      let applicationType = object["applicationType"]?.stringValue else { throw PulsePhoneError.protocolViolation }
                return PulsePhoneAppInfo(bundleID: bundleID, displayName: object["displayName"]?.stringValue,
                    version: object["version"]?.stringValue, applicationType: applicationType)
            }
        } catch { throw Self.submissionError(error, commandID: "app.list") }
    }

    public func perform(_ action: PulsePhoneAction) async throws -> PulsePhoneOperationResult {
        try checkCancellation()
        let plan: DeviceAction
        do { plan = try action.plan() }
        catch { throw PulsePhoneError.operationFailed(code: "invalidArgument", message: nil) }
        do {
            let response = try await waiting(plan.kind.rawValue) { try $0.perform(plan) }
            return try Self.result(response, commandID: plan.kind.rawValue)
        }
        catch { throw Self.submissionError(error, commandID: plan.kind.rawValue) }
    }

    static func submissionError(_ error: Error, commandID: String) -> PulsePhoneError {
        switch error {
        case RuntimeClientError.transportFailure(let number) where number == EAGAIN || number == EWOULDBLOCK:
            return .timedOut(commandID: commandID)
        case RuntimeClientError.closedBeforeResponse, RuntimeClientError.transportFailure, RuntimeClientError.invalidResponse:
            return .outcomeUnknown(commandID: commandID, commitState: "unknown")
        default: return PulsePhone.map(error)
        }
    }

    public func launch(bundleID: String, environment: [String: String] = [:]) async throws -> PulsePhoneOperationResult {
        try await perform(.launch(bundleID: bundleID, environment: environment))
    }

    public func install(ipaAt path: String) async throws -> PulsePhoneOperationResult { try await perform(.install(ipaAt: path)) }
    public func uninstall(bundleID: String) async throws -> PulsePhoneOperationResult { try await perform(.uninstall(bundleID: bundleID)) }
    public func home() async throws -> PulsePhoneOperationResult { try await perform(.home) }
    public func appSwitcher() async throws -> PulsePhoneOperationResult { try await perform(.appSwitcher) }
    public func lock() async throws -> PulsePhoneOperationResult { try await perform(.lock) }
    public func volumeUp() async throws -> PulsePhoneOperationResult { try await perform(.volumeUp) }
    public func volumeDown() async throws -> PulsePhoneOperationResult { try await perform(.volumeDown) }
    public func mute() async throws -> PulsePhoneOperationResult { try await perform(.mute) }
    public func tap(x: Double, y: Double) async throws -> PulsePhoneOperationResult { try await perform(.tap(x: x, y: y)) }
    public func swipe(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64) async throws -> PulsePhoneOperationResult {
        try await perform(.swipe(fromX: fromX, fromY: fromY, toX: toX, toY: toY, durationMilliseconds: durationMilliseconds))
    }
    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64) async throws -> PulsePhoneOperationResult {
        try await perform(.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY, durationMilliseconds: durationMilliseconds))
    }
    public func rotate(direction: PulsePhoneRotationDirection) async throws -> PulsePhoneOperationResult { try await perform(.rotate(direction)) }
    public func rotate(direction: String) async throws -> PulsePhoneOperationResult {
        guard let direction = PulsePhoneRotationDirection(rawValue: direction) else {
            throw PulsePhoneError.operationFailed(code: "invalidRotationDirection", message: nil)
        }
        return try await rotate(direction: direction)
    }
    public func type(_ text: String) async throws -> PulsePhoneOperationResult { try await perform(.type(text)) }

    public func prepare() async throws -> PulsePhoneOperationResult {
        try await prepare(onProgress: nil)
    }

    /// Performs device preparation and projects the Runtime preparation
    /// progress without exposing wire-level progress types.
    public func prepare(
        onProgress: (@Sendable (PulsePhoneProgress) -> Void)?
    ) async throws -> PulsePhoneOperationResult {
        try checkCancellation()
        do {
            let response = try await observing(onProgress).waiting("device.prepare") { try $0.control(.prepare) }
            return try Self.result(response, commandID: "device.prepare")
        } catch {
            throw Self.submissionError(error, commandID: "device.prepare")
        }
    }

    public func elementSnapshot(
        format: PulsePhoneElementSnapshotFormat = .json,
        onProgress: (@Sendable (PulsePhoneProgress) -> Void)? = nil
    ) async throws -> PulsePhoneElementSnapshot {
        let interruption = RuntimeClientElementSnapshotInterruption()
        return try await withTaskCancellationHandler(operation: {
            try checkCancellation()
            do {
                let actionID = CanonicalUUID(value: UUID())
                let requestID = CanonicalUUID(value: UUID())
                let response = try observing(onProgress).elementSnapshot(format: format == .png ? "both" : "json",
                    requestID: requestID, actionID: actionID, interruption: interruption)
                _ = try Self.result(response.result, commandID: "element.snapshot")
                guard (format == .png) == (response.annotation != nil) else { throw PulsePhoneError.protocolViolation }
                guard let value = response.result["value"]?.objectValue,
                      let capture = value["capture"]?.objectValue,
                      let captureSHA256 = capture["sha256"]?.stringValue,
                      let pixelWidth = capture["pixelWidth"]?.numberValue.flatMap({ try? $0.requireUInt64() }),
                      let pixelHeight = capture["pixelHeight"]?.numberValue.flatMap({ try? $0.requireUInt64() }),
                      let snapshotGeneration = value["snapshotGeneration"]?.numberValue.flatMap({ try? $0.requireUInt64() })
                else {
                    throw PulsePhoneSDKError.operationFailed(code: "invalidElementSnapshot", message: nil)
                }
                let annotationData = response.annotation.map { Data($0.artifact.bytes) }
                return PulsePhoneElementSnapshot(
                    jsonData: Data(RepositoryCanonicalJSON.encodeDocument(value)),
                    captureSHA256: captureSHA256,
                    pixelWidth: pixelWidth,
                    pixelHeight: pixelHeight,
                    snapshotGeneration: snapshotGeneration,
                    annotationPNGData: annotationData,
                    annotationSHA256: response.annotation.map { StableBytes.sha256Hex($0.artifact.bytes) }
                )
            } catch {
                throw Self.elementError(error, interruption: interruption)
            }
        }, onCancel: {
            interruption.interrupt()
        })
    }

    static func elementError(_ error: Error, interruption: RuntimeClientElementSnapshotInterruption) -> PulsePhoneError {
        let command = "element.snapshot"
        if case RuntimeClientError.interrupted = error {
            return interruption.submissionStarted
                ? .outcomeUnknown(commandID: command, commitState: "unknown")
                : .cancelled(commandID: command)
        }
        return submissionError(error, commandID: command)
    }

    public func screenshot() async throws -> PulsePhoneScreenshot {
        try checkCancellation()
        do {
            let actionID = CanonicalUUID(value: UUID())
            let requestID = CanonicalUUID(value: UUID())
            // screenshot.cli retains the output-path contract at the Runtime
            // boundary, but the SDK never writes there; bytes stay client-local.
            let clientLocalOutputPath = FileManager.default.temporaryDirectory
                .appendingPathComponent("pulsephone-sdk-\(requestID.canonicalString).png")
                .path
            let response = try await waiting("screenshot.cli") {
                try $0.screenshot(.client(output: clientLocalOutputPath), requestID: requestID, actionID: actionID)
            }
            _ = try Self.result(response.result, commandID: "screenshot.cli")
            guard let artifact = response.artifact else { throw PulsePhoneSDKError.operationFailed(code: response.result["error"]?.objectValue?["code"]?.stringValue ?? "missingArtifact", message: nil) }
            return PulsePhoneScreenshot(pngData: Data(artifact.bytes), sha256: StableBytes.sha256Hex(artifact.bytes), source: "device", connectionEpoch: response.acknowledgement.connectionEpoch, format: "png")
        } catch { throw Self.submissionError(error, commandID: "screenshot.cli") }
    }

    static func result(_ value: RepositoryJSONObject, commandID: String) throws -> PulsePhoneOperationResult {
        let commit = value["commitState"]?.stringValue ?? "unknown"
        let code = value["error"]?.objectValue?["code"]?.stringValue
        guard let outcome = value["outcome"]?.stringValue else { throw PulsePhoneError.protocolViolation }
        if outcome == StandardOutcome.outcomeUnknown.rawValue || code == "outcomeUnknown" {
            throw PulsePhoneError.outcomeUnknown(commandID: commandID, commitState: commit)
        }
        if outcome == StandardOutcome.cancelled.rawValue { throw PulsePhoneError.cancelled(commandID: commandID) }
        if outcome == StandardOutcome.partial.rawValue {
            throw PulsePhoneError.partial(code: code ?? "runtimeFailed", commitState: commit)
        }
        guard outcome == StandardOutcome.succeeded.rawValue else {
            guard outcome == StandardOutcome.failed.rawValue else { throw PulsePhoneError.protocolViolation }
            if code == "timedOut" { throw PulsePhoneError.timedOut(commandID: commandID) }
            if commit == "notCommitted" { throw PulsePhoneError.notCommitted(code: code ?? "runtimeFailed") }
            throw PulsePhoneError.operationFailed(code: code ?? "runtimeFailed", message: nil)
        }
        return PulsePhoneOperationResult(commandID: commandID,
            disposition: value["value"]?.objectValue?["disposition"]?.stringValue ?? value["disposition"]?.stringValue ?? "acknowledged",
            commitState: commit)
    }
}

extension PulsePhone {
    package static func currentAppPath() throws -> CanonicalAppPath {
        try CanonicalAppPath.resolveCurrentExecutable()
    }

    package static func ensureTelemetryRuntime(target: CanonicalUDID) throws -> RuntimeBootstrapResult {
        let phone = try bundledGUI()
        try phone.installation.validate()
        return try RuntimeBootstrapCoordinator().ensureRunning(for: target, from: phone.appPath)
    }
}

extension PulsePhoneDevice {
    package func telemetryHealth() throws -> RepositoryJSONObject {
        try client.health(canonicalUDID: canonicalUDID, activation: .existingOnly).result
    }
}
