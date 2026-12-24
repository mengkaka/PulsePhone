import Foundation
import PulsePhoneClientCore
import PulsePhoneSharedDefinitions

public struct PulsePhoneRuntimeStatus: Sendable, Equatable {
    public let state: String
    public let connected: Bool
    public let connectionEpoch: UInt64
    public let diagnosticsActive: Bool
    public let traceActive: Bool
}

public enum PulsePhoneRecordingKind: Sendable { case diagnostics, trace }

public struct PulsePhoneRecording: Sendable, Equatable {
    public let id: String
    public let absolutePath: String
    public let completeness: String?
}

extension PulsePhoneDevice {
    /// No bootstrap. A missing socket is distinct from an incompatible peer.
    public func runtimeStatus() async throws -> PulsePhoneRuntimeStatus? {
        do {
            let response = try await waiting("runtime.status.device") { try $0.control(.status) }
            _ = try Self.result(response, commandID: "runtime.status.device")
            guard let value = response["value"]?.objectValue,
                  value["canonicalUDID"]?.stringValue == udid,
                  let state = value["runtimeState"]?.stringValue,
                  case let .bool(connected)? = value["connected"],
                  let epoch = try value["connectionEpoch"]?.numberValue?.requireUInt64(),
                  case let .bool(diagnostics)? = value["diagnosticsSummary"]?.objectValue?["active"],
                  case let .bool(trace)? = value["traceSummary"]?.objectValue?["active"]
            else { throw PulsePhoneError.protocolViolation }
            return PulsePhoneRuntimeStatus(state: state, connected: connected, connectionEpoch: epoch,
                                           diagnosticsActive: diagnostics, traceActive: trace)
        } catch RuntimeClientError.socketUnavailable(let code) where code == ENOENT || code == ECONNREFUSED {
            return nil
        } catch { throw PulsePhone.map(error) }
    }

    public func stopRuntimeIfIdle() async throws -> PulsePhoneOperationResult {
        try checkCancellation()
        do {
            let backend = try ProductionRuntimeStopBackend(runtimeClient: client,
                runtimeExecutablePath: host.identity.bundlePath + "/Contents/Helpers/PulsePhoneRuntime")
            let result = try DeviceRuntimeStop(backend: backend).run(canonicalUDID: canonicalUDID, allowRetirement: false)
            return PulsePhoneOperationResult(commandID: "runtime.stop", disposition: result.disposition,
                commitState: result.stoppedTargetCount == 0 ? "notCommitted" : "committed")
        } catch RuntimeStopCommandError.runtimeBlocked {
            throw PulsePhoneError.notCommitted(code: "controlBusy")
        } catch RuntimeStopCommandError.generationBusy(.incompatible) {
            throw PulsePhoneError.incompatibleRuntime
        } catch RuntimeStopCommandError.generationBusy {
            throw PulsePhoneError.runtimeUnavailable
        } catch RuntimeStopCommandError.socketDidNotClose, RuntimeStopCommandError.runtimeLockStillBusy {
            throw PulsePhoneError.timedOut(commandID: "runtime.stop")
        } catch ProductionRuntimeStopBackendError.runtimeRequestFailed(let code) {
            throw PulsePhoneError.operationFailed(code: code, message: nil)
        } catch { throw Self.submissionError(error, commandID: "runtime.stop") }
    }

    public func startRecording(_ kind: PulsePhoneRecordingKind) async throws -> PulsePhoneRecording {
        try await recording(kind, starting: true)
    }

    public func stopRecording(_ kind: PulsePhoneRecordingKind) async throws -> PulsePhoneRecording {
        try await recording(kind, starting: false)
    }

    private func recording(_ kind: PulsePhoneRecordingKind, starting: Bool) async throws -> PulsePhoneRecording {
        let trace = kind == .trace
        let command = (trace ? "trace" : "diagnostics") + (starting ? ".start" : ".stop")
        let op: DeviceControl = trace ? (starting ? .startTrace : .stopTrace) : (starting ? .startDiagnostics : .stopDiagnostics)
        do {
            let response = try await waiting(command) { try $0.control(op) }
            _ = try Self.result(response, commandID: command)
            guard let value = response["value"]?.objectValue,
                  let id = value[trace ? "traceID" : "diagnosticsSessionID"]?.stringValue,
                  (try? CanonicalUUID(id)) != nil, let path = value["absolutePath"]?.stringValue, path.hasPrefix("/")
            else { throw PulsePhoneError.protocolViolation }
            return PulsePhoneRecording(id: id, absolutePath: path, completeness: value["completeness"]?.stringValue)
        } catch RuntimeClientError.socketUnavailable where !starting {
            throw PulsePhoneError.notCommitted(code: trace ? "noActiveTrace" : "noActiveDiagnostics")
        } catch { throw Self.submissionError(error, commandID: command) }
    }

    public func developerServicesReady() async throws -> Bool {
        let info = try await info()
        do { return try servicesReady(osVersion: info.osVersion) }
        catch RuntimeClientError.socketUnavailable { return false }
        catch { throw PulsePhone.map(error) }
    }

    package func servicesReady(osVersion: String) throws -> Bool {
        let major = UInt64(osVersion.split(separator: ".").first ?? "") ?? 0
        let required = major >= 17 ? ["button.home", "text.key", "screenshot.cli"] : ["app.launch", "screenshot.cli"]
        let response = try control(.availability)
        _ = try Self.result(response, commandID: "developerImage.check")
        guard let commands = response["value"]?.objectValue?["commands"]?.arrayValue else { throw PulsePhoneError.protocolViolation }
        var states = [String: String]()
        for entry in commands {
            guard let item = entry.objectValue, let id = item["commandID"]?.stringValue,
                  let state = item["state"]?.stringValue, states.updateValue(state, forKey: id) == nil
            else { throw PulsePhoneError.protocolViolation }
        }
        return required.allSatisfy { states[$0] == "enabled" }
    }
}
