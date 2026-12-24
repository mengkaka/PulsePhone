import PulsePhoneCLI
import PulsePhoneClientCore
import PulsePhoneDeveloperImageAssets
import PulsePhoneLogging
@testable import PulsePhoneSDK
import PulsePhoneSharedDefinitions

func fixtureCLI(
    makeStaticSurface: @escaping PulsePhoneCLIProcess.StaticSurfaceFactory = { try CLIStaticSurface.bundled() },
    makeProductVersion: @escaping PulsePhoneCLIProcess.ProductVersionFactory = { throw CLIProductionBackendError.standard(code: "internalFailure") },
    selfInstall: @escaping PulsePhoneCLIProcess.SelfInstall = { throw CLIProductionBackendError.standard(code: "internalFailure") },
    makeAgentSkillManager: @escaping PulsePhoneCLIProcess.AgentSkillManagerFactory = { throw CLIProductionBackendError.standard(code: "internalFailure") },
    makeQueries: @escaping @Sendable () throws -> LocalDeviceQueries,
    makeDeveloperImageDiagnostics: @escaping PulsePhoneCLIProcess.DeveloperImageDiagnosticsFactory = { throw CLIProductionBackendError.standard(code: "internalFailure") },
    makeActionLogMaintenance: @escaping PulsePhoneCLIProcess.ActionLogMaintenanceFactory = { throw CLIProductionBackendError.standard(code: "internalFailure") },
    runtimeRequest: @escaping PulsePhoneDevice.Fixture = { _, _, _, _, _ in throw CLIProductionBackendError.standard(code: "runtimeFailed") },
    preparationProgressOutput: @escaping PulsePhoneCLIProcess.PreparationProgressOutput = { _ in },
    runtimeStop: @escaping PulsePhoneCLIProcess.RuntimeStop = { _, _ in throw CLIProductionBackendError.standard(code: "runtimeFailed") },
    elementSnapshotRequest: @escaping PulsePhoneCLIProcess.ElementSnapshotRequest = { _, _, _, _, _ in throw CLIProductionBackendError.standard(code: "runtimeFailed") },
    screenshotRequest: @escaping PulsePhoneCLIProcess.ScreenshotRequest = { _, _, _, _ in throw CLIProductionBackendError.standard(code: "runtimeFailed") },
    liveOpen: @escaping PulsePhoneCLIProcess.LiveOpen = { _, _, _ in throw CLIProductionBackendError.standard(code: "guiHostUnavailable") }
) -> PulsePhoneCLIProcess {
    PulsePhoneCLIProcess(makeStaticSurface: makeStaticSurface, makeProductVersion: makeProductVersion, selfInstall: selfInstall,
        makeAgentSkillManager: makeAgentSkillManager, makeQueries: { try PulsePhoneDiscovery(fixture: makeQueries()) },
        makeDeveloperImageDiagnostics: makeDeveloperImageDiagnostics, makeActionLogMaintenance: makeActionLogMaintenance,
        device: { PulsePhoneDevice(testTarget: $0, fixture: runtimeRequest) }, preparationProgressOutput: preparationProgressOutput,
        runtimeStop: runtimeStop, elementSnapshotRequest: elementSnapshotRequest, screenshotRequest: screenshotRequest, liveOpen: liveOpen)
}
