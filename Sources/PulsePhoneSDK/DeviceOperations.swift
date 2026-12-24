import Foundation
import PulsePhoneClientCore
import PulsePhoneCommandPlanner
import PulsePhoneSharedDefinitions
import PulsePhoneWire

/// A closed set of operations; callers cannot select a route, transport, or schema.
public enum PulsePhoneAction: Sendable {
    case home, appSwitcher, lock, volumeUp, volumeDown, mute
    case tap(x: Double, y: Double)
    case swipe(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64)
    case drag(fromX: Double, fromY: Double, toX: Double, toY: Double, durationMilliseconds: UInt64)
    case rotate(PulsePhoneRotationDirection)
    case type(String), clearText, nextInputSource
    case key(String, count: UInt64 = 1, command: Bool = false, control: Bool = false, option: Bool = false, shift: Bool = false)
    case cursor(move: String, count: UInt64 = 1, select: Bool = false)
    case launch(bundleID: String, environment: [String: String] = [:])
    case install(ipaAt: String), uninstall(bundleID: String)

    // Expand the shortest round-tripping spelling, never round a tiny positive
    // value down to an edge. ArgumentNormalizer still enforces range and scale.
    private static func coordinate(_ value: Double) -> String {
        let text = String(value)
        guard value > 0, value < 1, let e = text.firstIndex(of: "e"),
              let exponent = Int(text[text.index(after: e)...]), exponent < 0 else { return text }
        let digits = text[..<e].filter { $0 != "." }
        return "0." + String(repeating: "0", count: -exponent - 1) + digits
    }

    private static func point(_ x: Double, _ y: Double) -> String {
        "\(coordinate(x)),\(coordinate(y))"
    }

    func plan() throws -> DeviceAction {
        switch self {
        case .home: try DeviceAction(.home)
        case .appSwitcher: try DeviceAction(.appSwitcher)
        case .lock: try DeviceAction(.lock)
        case .volumeUp: try DeviceAction(.volumeUp)
        case .volumeDown: try DeviceAction(.volumeDown)
        case .mute: try DeviceAction(.mute)
        case let .tap(x, y): try DeviceAction(.tap, ["point": Self.point(x, y)])
        case let .swipe(x, y, u, v, ms): try DeviceAction(.swipe, ["from": Self.point(x, y), "to": Self.point(u, v), "durationMs": String(ms)])
        case let .drag(x, y, u, v, ms): try DeviceAction(.drag, ["from": Self.point(x, y), "to": Self.point(u, v), "durationMs": String(ms)])
        case .rotate(let direction): try DeviceAction(.rotate, ["direction": direction.rawValue])
        case .type(let text): try DeviceAction(.type, ["text": text])
        case .clearText: try DeviceAction(.clear)
        case .nextInputSource: try DeviceAction(.nextSource)
        case let .key(key, count, command, control, option, shift):
            try DeviceAction(.key, ["key": key, "repeat": String(count), "command": String(command), "control": String(control), "option": String(option), "shift": String(shift)])
        case let .cursor(move, count, select):
            try DeviceAction(.cursor, ["move": move, "count": String(count), "select": String(select)])
        case let .launch(bundle, environment):
            try DeviceAction(.launch, environment.isEmpty ? ["bundleID": bundle] : ["bundleID": bundle, "environment": LaunchEnvironment.encode(environment)])
        case .install(let path): try DeviceAction(.install, ["ipaPath": path])
        case .uninstall(let bundle): try DeviceAction(.uninstall, ["bundleID": bundle])
        }
    }
}

/// CLI lexemes are validated before conversion (do not round decimal strings via Double).
package struct DeviceAction: Sendable {
    package enum Kind: String, CaseIterable, Sendable {
        case home = "button.home", lock = "button.lock", appSwitcher = "button.appSwitcher"
        case volumeDown = "button.volumeDown", volumeUp = "button.volumeUp", mute = "button.mute"
        case tap = "touch.tap", swipe = "touch.swipe", drag = "touch.drag", rotate = "device.rotate"
        case type = "text.type", key = "text.key", cursor = "text.cursor", clear = "text.clear", nextSource = "text.inputSource.next"
        case list = "app.list", launch = "app.launch", install = "app.install", uninstall = "app.uninstall"

        var schema: String {
            switch self {
            case .home, .lock, .appSwitcher, .volumeUp, .volumeDown, .mute: "none.v1"
            case .tap: "normalizedPoint.v1"
            case .swipe, .drag: "linearGesture.v1"
            case .rotate: "rotateDirection.v2"
            case .type: "utf8Text.v1"
            case .key: "textKey.v1"
            case .cursor: "textCursor.v1"
            case .clear, .nextSource, .list: "optionalTarget.v1"
            case .launch: "appLaunch.v1"
            case .install: "ipaPath.v1"
            case .uninstall: "bundleID.v1"
            }
        }
    }
    let kind: Kind
    let arguments: [String: String]

    package init(_ kind: Kind, _ inputs: [String: String] = [:]) throws {
        self.kind = kind
        let normalized = try ArgumentNormalizer.normalize(schemaID: kind.schema, raw: inputs)
        arguments = normalized.values.mapValues {
            switch $0 {
            case .point(let p): "\(p.x),\(p.y)"
            case .string(let value): value
            case .uint64(let value): String(value)
            }
        }
    }
}

package enum DeviceControl: Sendable {
    case prepare, beginLivePreparation, status, stopIfIdle, availability, clearLogs
    case startTrace, stopTrace, startDiagnostics, stopDiagnostics

    var operation: RuntimeOperationID {
        switch self {
        case .prepare, .beginLivePreparation: .runtimePrepareCapabilities
        case .status: .runtimeRuntimeStatus
        case .stopIfIdle: .runtimeStopIfIdle
        case .availability: .runtimeGetAvailabilitySnapshot
        case .clearLogs: .runtimeClearActionLogs
        case .startTrace: .runtimeStartReplayTrace
        case .stopTrace: .runtimeStopReplayTrace
        case .startDiagnostics: .runtimeStartDiagnostics
        case .stopDiagnostics: .runtimeStopDiagnostics
        }
    }
    var activation: RuntimeClientActivation {
        switch self {
        case .prepare, .beginLivePreparation, .startTrace, .startDiagnostics: .ensureRunning
        default: .existingOnly
        }
    }
}

func object(_ members: [(String, RepositoryJSONValue)]) throws -> RepositoryJSONObject {
    try RepositoryJSONObject(members: members.map { RepositoryJSONMember(key: $0.0, value: $0.1) })
}

extension PulsePhoneDevice {
    package func perform(_ action: DeviceAction) throws -> RepositoryJSONObject {
        let id = action.kind.rawValue
        return try send(.commandSubmit, try commandBody(id, actionID: CanonicalUUID(value: UUID()), arguments: action.arguments),
                        activation: .ensureRunning, timeout: RuntimeClient.commandRequestTimeoutSeconds(id))
    }

    package func control(_ control: DeviceControl, requestID: CanonicalUUID = CanonicalUUID(value: UUID())) throws -> RepositoryJSONObject {
        var fields: [(String, RepositoryJSONValue)] = [("canonicalUDID", .string(udid))]
        if control == .prepare || control == .beginLivePreparation {
            fields.append(("mode", .string(control == .prepare ? "waitForTerminal" : "startOnly")))
        }
        return try send(control.operation, object(fields), activation: control.activation,
                        timeout: control == .prepare ? nil : RuntimeClient.requestTimeoutSeconds, requestID: requestID)
    }

    private func send(_ operation: RuntimeOperationID, _ body: RepositoryJSONObject,
                      activation: RuntimeClientActivation, timeout: Int?, requestID: CanonicalUUID = CanonicalUUID(value: UUID())) throws -> RepositoryJSONObject {
        if let fixture { return try fixture(operation, canonicalUDID, body, activation, requestID) }
        return try client.request(operation: operation, canonicalUDID: canonicalUDID, body: body,
                                  activation: activation, requestID: requestID, timeoutSeconds: timeout,
                                  onPreparationProgress: progress).result
    }

    private func commandBody(_ command: String, actionID: CanonicalUUID, arguments: [String: String], parent: CanonicalUUID? = nil) throws -> RepositoryJSONObject {
        var fields: [(String, RepositoryJSONValue)] = [
            ("actionID", .string(actionID.canonicalString)), ("canonicalUDID", .string(udid)),
            ("commandID", .string(command)),
            ("normalizedArguments", .object(try object(arguments.map { ($0.key, .string($0.value)) }))),
        ]
        if let parent { fields.append(("parentActionID", .string(parent.canonicalString))) }
        return try object(fields)
    }

    package enum ScreenshotOrigin: Sendable {
        case client(output: String)
        case window(parent: CanonicalUUID)
    }

    package func screenshot(_ origin: ScreenshotOrigin, requestID: CanonicalUUID, actionID: CanonicalUUID) throws -> RuntimeClientScreenshotResponse {
        let body: RepositoryJSONObject
        let timeout: Int
        switch origin {
        case .client(let output):
            body = try commandBody("screenshot.cli", actionID: actionID, arguments: ["outputPath": output])
            timeout = RuntimeClient.preparationRequestTimeoutSeconds
        case .window(let parent):
            body = try commandBody("screenshot.gui", actionID: actionID, arguments: [:], parent: parent)
            timeout = RuntimeClient.requestTimeoutSeconds
        }
        return try client.requestScreenshot(canonicalUDID: canonicalUDID, body: body, activation: .ensureRunning,
                                            requestID: requestID, timeoutSeconds: timeout, onPreparationProgress: progress)
    }

    package func elementSnapshot(format: String, analyzers: String? = nil, requestID: CanonicalUUID, actionID: CanonicalUUID,
                                 interruption: RuntimeClientElementSnapshotInterruption) throws -> RuntimeClientElementSnapshotResponse {
        guard ["json", "both", "annotated"].contains(format) else { throw RuntimeClientError.invalidResponse }
        var arguments = ["format": format]
        arguments["internalAnalyzers"] = analyzers
        return try client.requestElementSnapshot(canonicalUDID: canonicalUDID,
            body: commandBody("element.snapshot", actionID: actionID, arguments: arguments), activation: .ensureRunning,
            requestID: requestID, expectsAnnotation: format != "json", interruption: interruption,
            timeoutSeconds: RuntimeClient.preparationRequestTimeoutSeconds, onPreparationProgress: progress)
    }

    package func liveSession() throws -> PulsePhoneSession {
        try PulsePhoneSession(session: client.openLiveSession(canonicalUDID: canonicalUDID, activation: .ensureRunning))
    }
}
