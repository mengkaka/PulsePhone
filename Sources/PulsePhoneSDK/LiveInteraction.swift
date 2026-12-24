import Foundation
import PulsePhoneClientCore
import PulsePhoneRuntimeState
import PulsePhoneSharedDefinitions

/// Read from the attached owner. A token from another session cannot be used
/// as the coordinate basis for this session, even on the same device.
public struct PulsePhoneLiveState: Sendable, Equatable {
    fileprivate let owner: CanonicalUUID
    public let connectionEpoch: UInt64
    public let stateRevision: UInt64
    public let geometryRevision: UInt64
}

public enum PulsePhoneOrientation: String, Sendable {
    case portrait, portraitUpsideDown, landscapeLeft, landscapeRight
}

extension PulsePhoneSession {
    public func state() throws -> PulsePhoneLiveState {
        try checkCancellation()
        do {
            let value = try availability()
            guard let attachment = currentAttachment,
                  value["canonicalUDID"]?.stringValue == attachment.canonicalUDID.rawValue,
                  let epoch = try value["connectionEpoch"]?.numberValue?.requireUInt64(),
                  epoch == attachment.connectionEpoch,
                  let revision = try value["stateRevision"]?.numberValue?.requireUInt64(),
                  let geometry = try value["geometryRevision"]?.numberValue?.requireUInt64()
            else { throw PulsePhoneError.targetMismatch }
            return PulsePhoneLiveState(owner: attachment.liveOwnerID, connectionEpoch: epoch,
                                       stateRevision: revision, geometryRevision: geometry)
        } catch { throw PulsePhone.map(error) }
    }

    /// The caller supplies the logical size and orientation of its own capture,
    /// not a guessed device model. The Runtime must accept that exact geometry.
    public func withPointer(state: PulsePhoneLiveState, logicalWidth: UInt64, logicalHeight: UInt64,
                            orientation: PulsePhoneOrientation, x: Double, y: Double,
                            _ body: (_ move: (Double, Double) throws -> Void) throws -> Void) throws {
        guard let direction = DisplayOrientationDTO(rawValue: orientation.rawValue),
              let geometry = try? DisplayGeometryDTO(connectionEpoch: state.connectionEpoch,
                  geometryRevision: state.geometryRevision, logicalHeight: logicalHeight,
                  logicalWidth: logicalWidth, orientation: direction)
        else { throw PulsePhoneError.operationFailed(code: "invalidGeometry", message: nil) }
        var point = try Self.normalized(x, y)
        try interact(.pointer(geometry), state: state) { accepted, send in
            guard let accepted, accepted.connectionEpoch == geometry.connectionEpoch,
                  accepted.geometryRevision > 0,
                  geometry.geometryRevision == 0 || accepted.geometryRevision == geometry.geometryRevision,
                  accepted.logicalWidth == logicalWidth, accepted.logicalHeight == logicalHeight,
                  accepted.orientation == direction
            else { throw PulsePhoneError.operationFailed(code: "geometryInvalidated", message: nil) }
            let assertion = GeometryAssertionDTO(expectedConnectionEpoch: accepted.connectionEpoch,
                                                 expectedGeometryRevision: accepted.geometryRevision)
            func emit(_ kind: RuntimePointerFrameKind) throws {
                let edge = point.0 == "0" ? "left" : point.0 == "1" ? "right" :
                    point.1 == "0" ? "top" : point.1 == "1" ? "bottom" : "none"
                try send(.pointer(kind, edge: edge, geometry: assertion, x: point.0, y: point.1))
            }
            try emit(.begin)
            try body { x, y in
                point = try Self.normalized(x, y)
                try emit(.move)
            }
            try emit(.end)
        }
    }

    private static func normalized(_ x: Double, _ y: Double) throws -> (String, String) {
        guard let value = try? PulsePhoneAction.tap(x: x, y: y).plan().arguments["point"],
              case let parts = value.split(separator: ","), parts.count == 2
        else { throw PulsePhoneError.operationFailed(code: "invalidCoordinate", message: nil) }
        return (String(parts[0]), String(parts[1]))
    }

    /// Frames contain the complete set of currently pressed keyboard-page HID
    /// usages. This API neither monitors the host keyboard nor requests TCC.
    public func withKeyboard(state: PulsePhoneLiveState,
                             _ body: (_ pressed: (Set<UInt16>) throws -> Void) throws -> Void) throws {
        try interact(.keyboard, state: state) { _, send in
            var released = false
            try body { usages in
                guard usages.allSatisfy({ (1...0xe7).contains($0) }) else {
                    throw PulsePhoneError.operationFailed(code: "invalidArgument", message: nil)
                }
                try send(.keyboard(usages.sorted().map(UInt64.init)))
                released = usages.isEmpty
            }
            if !released { try send(.keyboard([])) }
        }
    }

    private func interact(_ input: LiveInput, state: PulsePhoneLiveState,
                          _ body: (DisplayGeometryDTO?, @escaping (LiveFrame) throws -> Void) throws -> Void) throws {
        try checkCancellation()
        guard let attachment = currentAttachment, state.owner == attachment.liveOwnerID,
              state.connectionEpoch == attachment.connectionEpoch else { throw PulsePhoneError.targetMismatch }
        let stream: ProductionRuntimeLiveStream
        do {
            stream = try openStream(input, actionID: CanonicalUUID(value: UUID()), interactionID: CanonicalUUID(value: UUID()))
        } catch { throw PulsePhoneDevice.submissionError(error, commandID: input.commandID) }
        var sequence: UInt64 = 0
        do {
            try body(stream.acceptedGeometry) { frame in
                try checkCancellation()
                guard self.currentAttachment == attachment else { throw PulsePhoneError.targetMismatch }
                do {
                    try self.sendFrame(stream: stream, sequence: sequence, frame: frame, clientSubmittedMonotonicNanoseconds: nil)
                } catch { throw PulsePhoneDevice.submissionError(error, commandID: input.commandID) }
                sequence += 1
            }
            try checkCancellation()
        } catch {
            do { _ = try cancelStream(stream, reason: "clientInterrupted") }
            catch { throw PulsePhoneError.operationFailed(code: "cleanupFailed", message: nil) }
            throw error
        }
        let receipt: RepositoryJSONObject
        do {
            receipt = try closeStream(stream, expectedLastSequence: sequence - 1,
                                          reason: stream.acceptedGeometry == nil ? "allReleased" : "completed")
        } catch {
            _ = try? cancelStream(stream, reason: "ownerLost")
            throw PulsePhoneError.operationFailed(code: "cleanupFailed", message: nil)
        }
        guard receipt["cleanupDisposition"]?.stringValue == "acknowledged",
              receipt["interactionID"]?.stringValue == stream.interactionID.canonicalString,
              receipt["sessionID"]?.stringValue == stream.sessionID.canonicalString,
              (try? receipt["lastAcceptedSeq"]?.numberValue?.requireUInt64()) == sequence - 1
        else { throw PulsePhoneError.outcomeUnknown(commandID: input.commandID, commitState: "unknown") }
    }
}
