import Foundation
import PulsePhoneClientCore
import PulsePhoneRuntimeState
import PulsePhoneSharedDefinitions

public enum PulsePhoneSessionEvent: Sendable, Equatable {
    case availabilityChanged, disconnected, runtimeFailure, transportLost, streamClosed
}

/// A single owner connection. All stream mutation and teardown are serialized
/// by the underlying session, including when a transport failure races close.
public final class PulsePhoneSession: Sendable {
    private let session: ProductionRuntimeLiveSession
    init(session: ProductionRuntimeLiveSession) { self.session = session }

    public func attach() throws -> PulsePhoneSessionAttachment {
        do {
            let value = try session.attach()
            return PulsePhoneSessionAttachment(liveOwnerID: value.liveOwnerID.canonicalString,
                subscriptionID: value.subscriptionID.canonicalString, connectionEpoch: value.connectionEpoch,
                stateRevision: value.stateRevision)
        } catch { throw PulsePhone.map(error) }
    }

    public func observe(_ receive: @escaping @Sendable (PulsePhoneSessionEvent) -> Void) {
        session.setRuntimeEventHandler { event in
            switch event["eventKind"]?.stringValue {
            case "deviceDisconnected": receive(.disconnected)
            case "runtimeFatal": receive(.runtimeFailure)
            case "streamClosed": receive(.streamClosed)
            case "availabilityInvalidated": receive(.availabilityChanged)
            default: break
            }
        }
        session.setTransportFailureHandler { _ in receive(.transportLost) }
    }

    public func perform(_ action: PulsePhoneAction) throws -> PulsePhoneOperationResult {
        try checkCancellation()
        guard currentAttachment != nil else { throw PulsePhoneError.operationFailed(code: "notAttached", message: nil) }
        let plan: DeviceAction
        do { plan = try action.plan() }
        catch { throw PulsePhoneError.operationFailed(code: "invalidArgument", message: nil) }
        do {
            return try PulsePhoneDevice.result(submit(.device(plan), actionID: CanonicalUUID(value: UUID())), commandID: plan.kind.rawValue)
        } catch { throw PulsePhoneDevice.submissionError(error, commandID: plan.kind.rawValue) }
    }

    public func close() throws {
        defer {
            session.setRuntimeEventHandler(nil)
            session.setTransportFailureHandler(nil)
            session.setRuntimeObservationHandler(nil)
            session.setObservationResetHandler(nil)
        }
        do { try session.close() }
        catch { throw PulsePhoneError.operationFailed(code: "cleanupFailed", message: nil) }
    }

    package var clientInstanceID: CanonicalUUID { session.clientInstanceID }
    package var currentAttachment: LiveAttachment? { session.currentAttachment }
    package var ownedStreamCount: Int { session.ownedStreamCount }
    package func setRuntimeEventHandler(_ handler: (@Sendable (RepositoryJSONObject) -> Void)?) { session.setRuntimeEventHandler(handler) }
    package func setRuntimeObservationHandler(_ handler: (@Sendable (RuntimeObservation) -> Void)?) { session.setRuntimeObservationHandler(handler) }
    package func setObservationResetHandler(_ handler: (@Sendable (ObservationStreamReset) -> Void)?) { session.setObservationResetHandler(handler) }
    package func setTransportFailureHandler(_ handler: (@Sendable (RuntimeClientError) -> Void)?) { session.setTransportFailureHandler(handler) }
    package func prepareCapabilities() throws -> RepositoryJSONObject { try session.prepareCapabilities() }
    package func attach(observationTopics: [String]) throws -> LiveAttachment { try session.attach(observationTopics: observationTopics) }
    package func availability() throws -> RepositoryJSONObject { try session.availability() }
    package func markLiveCaptureReady(captureActivationID: CanonicalUUID) throws -> ProductionRuntimeCaptureReadyTransition {
        try session.markLiveCaptureReady(captureActivationID: captureActivationID)
    }
    package func submit(_ action: LiveAction, actionID: CanonicalUUID) throws -> RepositoryJSONObject {
        try session.submit(commandID: action.commandID, rawArguments: action.arguments, actionID: actionID)
    }
    package func recordScreenshot(_ event: LiveScreenshotAudit) throws {
        guard event.target == session.canonicalUDID else { throw RuntimeClientError.targetMismatch }
        try session.recordLocalAction(event.body(clientInstanceID: clientInstanceID))
    }
    package func openStream(_ input: LiveInput, actionID: CanonicalUUID, interactionID: CanonicalUUID) throws -> ProductionRuntimeLiveStream {
        try session.openStream(commandID: input.commandID, rawArguments: input.arguments, actionID: actionID, interactionID: interactionID)
    }
    package func sendFrame(stream: ProductionRuntimeLiveStream, sequence: UInt64, frame: LiveFrame,
                           clientSubmittedMonotonicNanoseconds: UInt64?) throws {
        try session.sendFrame(stream: stream, sequence: sequence, frameKind: frame.kind, payload: frame.payload(),
                              clientSubmittedMonotonicNanoseconds: clientSubmittedMonotonicNanoseconds)
    }
    package func closeStream(_ stream: ProductionRuntimeLiveStream, expectedLastSequence: UInt64?, reason: String) throws -> RepositoryJSONObject {
        try session.closeStream(stream, expectedLastSequence: expectedLastSequence, reason: reason)
    }
    package func cancelStream(_ stream: ProductionRuntimeLiveStream, reason: String) throws -> RepositoryJSONObject {
        try session.cancelStream(stream, reason: reason)
    }
    package func detach() throws -> LiveDetachResult { try session.detach() }
}

package enum LiveAction: Sendable {
    case device(DeviceAction)
    case softwareKeyboard(windowID: String)

    package init(toolbar id: String, inputs: [String: String]) throws {
        if id == "gui.softwareKeyboard.toggle", let window = inputs["windowID"], !window.isEmpty {
            self = .softwareKeyboard(windowID: window)
        } else {
            guard let kind = DeviceAction.Kind(rawValue: id) else { throw RuntimeClientError.invalidResponse }
            self = .device(try DeviceAction(kind, inputs))
        }
    }
    package var commandID: String {
        switch self {
        case .device(let plan): plan.kind.rawValue
        case .softwareKeyboard: "gui.softwareKeyboard.toggle"
        }
    }
    package var arguments: [String: String] {
        switch self {
        case .device(let plan): plan.arguments
        case .softwareKeyboard(let window): ["windowID": window]
        }
    }
}

package enum LiveInput: Sendable {
    case pointer(DisplayGeometryDTO)
    case keyboard
    package var commandID: String {
        switch self {
        case .pointer: "gui.pointer.interaction"
        case .keyboard: "gui.keyboard.interaction"
        }
    }
    var arguments: [String: String] {
        switch self {
        case .pointer(let geometry):
            ["geometryRevision": String(geometry.geometryRevision), "logicalHeight": String(geometry.logicalHeight),
             "logicalWidth": String(geometry.logicalWidth), "orientation": geometry.orientation.rawValue]
        case .keyboard: [:]
        }
    }
}

package enum LiveFrame: Sendable {
    case pointer(RuntimePointerFrameKind, edge: String, geometry: GeometryAssertionDTO, x: String, y: String)
    case keyboard([UInt64])
    package var kind: String {
        switch self {
        case .pointer(let kind, _, _, _, _): kind.rawValue
        case .keyboard: "pressedSet"
        }
    }
    package func payload() throws -> RepositoryJSONObject {
        switch self {
        case let .pointer(_, edge, geometry, x, y):
            try object([("edge", .string(edge)), ("expectedConnectionEpoch", .number(.uint64(geometry.expectedConnectionEpoch))),
                        ("expectedGeometryRevision", .number(.uint64(geometry.expectedGeometryRevision))),
                        ("x", .string(x)), ("y", .string(y))])
        case .keyboard(let usages): try object([("usages", .array(usages.map { .number(.uint64($0)) }))])
        }
    }
}
