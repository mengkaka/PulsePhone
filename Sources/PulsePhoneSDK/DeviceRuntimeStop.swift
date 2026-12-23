import PulsePhoneClientCore
import PulsePhoneSharedDefinitions

package enum RuntimeStopGenerationState: Equatable, Sendable {
    case absent
    case compatible
    case exiting
    case identityUnknown
    case incompatible
    case orphanHelpers
}

package enum RuntimeStopRequestKind: Equatable, Sendable {
    case retireIfIdle
    case stopIfIdle
}

package enum RuntimeStopCommandError: Error, Equatable, Sendable {
    case generationBusy(RuntimeStopGenerationState)
    case runtimeBlocked
    case runtimeLockStillBusy
    case socketDidNotClose
}

package protocol RuntimeStopBackend: Sendable {
    func acquireBootstrapLock(canonicalUDID: CanonicalUDID) throws
    func releaseBootstrapLock()
    func recheck(canonicalUDID: CanonicalUDID) throws -> RuntimeStopGenerationState
    func waitOrRecover(
        canonicalUDID: CanonicalUDID,
        state: RuntimeStopGenerationState
    ) throws -> Bool
    func requestStop(
        canonicalUDID: CanonicalUDID,
        kind: RuntimeStopRequestKind
    ) throws -> Bool
    func waitForSocketEOF(canonicalUDID: CanonicalUDID) throws -> Bool
    func probeRuntimeLockReleased(canonicalUDID: CanonicalUDID) throws -> Bool
}

package struct RuntimeStopCommandResult: Codable, Equatable, Sendable {
    package let disposition: String
    package let stoppedTargetCount: Int

    package init(disposition: String, stoppedTargetCount: Int) {
        self.disposition = disposition
        self.stoppedTargetCount = stoppedTargetCount
    }
}

package struct DeviceRuntimeStop: Sendable {
    private let backend: any RuntimeStopBackend

    package init(backend: any RuntimeStopBackend) {
        self.backend = backend
    }

    package func run(canonicalUDID: CanonicalUDID, allowRetirement: Bool = true) throws -> RuntimeStopCommandResult {
        try backend.acquireBootstrapLock(canonicalUDID: canonicalUDID)
        defer { backend.releaseBootstrapLock() }
        var state = try backend.recheck(canonicalUDID: canonicalUDID)
        if state == .absent {
            return RuntimeStopCommandResult(disposition: "alreadyStopped", stoppedTargetCount: 0)
        }
        if state == .identityUnknown {
            throw RuntimeStopCommandError.generationBusy(state)
        }
        if state == .exiting || state == .orphanHelpers {
            guard try backend.waitOrRecover(
                canonicalUDID: canonicalUDID,
                state: state
            ) else {
                throw RuntimeStopCommandError.generationBusy(state)
            }
            state = try backend.recheck(canonicalUDID: canonicalUDID)
            if state == .absent {
                return RuntimeStopCommandResult(disposition: "alreadyStopped", stoppedTargetCount: 0)
            }
        }
        let kind: RuntimeStopRequestKind
        switch state {
        case .compatible: kind = .stopIfIdle
        case .incompatible where allowRetirement: kind = .retireIfIdle
        default: throw RuntimeStopCommandError.generationBusy(state)
        }
        guard try backend.requestStop(
            canonicalUDID: canonicalUDID,
            kind: kind
        ) else {
            throw RuntimeStopCommandError.runtimeBlocked
        }
        guard try backend.waitForSocketEOF(canonicalUDID: canonicalUDID) else {
            throw RuntimeStopCommandError.socketDidNotClose
        }
        guard try backend.probeRuntimeLockReleased(canonicalUDID: canonicalUDID) else {
            throw RuntimeStopCommandError.runtimeLockStillBusy
        }
        return RuntimeStopCommandResult(disposition: "stopped", stoppedTargetCount: 1)
    }

}
