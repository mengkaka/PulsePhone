import PulsePhoneSDK
import PulsePhoneSharedDefinitions

package struct RuntimeStopCommand: Sendable {
    private let backend: any RuntimeStopBackend

    package init(backend: any RuntimeStopBackend) {
        self.backend = backend
    }

    package func run(
        canonicalUDID: CanonicalUDID,
        outputMode: CLIOutputMode
    ) throws -> CLITerminalOutput {
        let result = try DeviceRuntimeStop(backend: backend).run(canonicalUDID: canonicalUDID)
        return try CLIOutputAdapter(mode: outputMode).success(
            commandID: "runtime.stop",
            target: .device(canonicalUDID),
            result: result,
            human: result.disposition == "stopped" ? "Stopped" : "Already stopped"
        )
    }
}
