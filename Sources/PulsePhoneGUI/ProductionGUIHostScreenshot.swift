import Darwin
import Foundation
import enum PulsePhoneClientCore.RuntimeClientError
import PulsePhoneSDK
import PulsePhoneMedia
import PulsePhoneSharedDefinitions

enum ProductionGUIScreenshotDeviceError: Error, Equatable, Sendable {
    case terminal(errorCode: String)

    var errorCode: String {
        switch self {
        case .terminal(let errorCode): errorCode
        }
    }
}

final class ProductionGUIScreenshotRootLogger: GUIScreenshotRootLogging, Sendable {
    typealias Submit = @Sendable (LiveScreenshotAudit) -> Void
    private let submit: Submit

    init(submit: @escaping Submit) { self.submit = submit }

    func recordBestEffort(_ event: GUIScreenshotRootEvent) {
        switch event {
        case .begin(let actionID, let target):
            submit(LiveScreenshotAudit(actionID: actionID, target: target))
        case .terminal(let actionID, let target, let outcome):
            guard let result = LiveScreenshotAudit.Outcome(rawValue: outcome.rawValue) else { return }
            submit(LiveScreenshotAudit(actionID: actionID, target: target, outcome: result))
        }
    }
}

final class ProductionGUIScreenshotFlowBox: @unchecked Sendable {
    private var flow: ScreenshotSaveFlow
    private let lock = NSLock()

    init(flow: ScreenshotSaveFlow) {
        self.flow = flow
    }

    func cancel() throws {
        try lock.withLock { try flow.cancel() }
    }

    func save(
        absoluteOutputPath: String,
        replaceExisting: Bool,
        selectedAtNanoseconds: UInt64,
        previewFrame: ScreenshotPreviewFrame?,
        currentBinding: VideoBindingIdentity?,
        childActionID: CanonicalUUID,
        tempID: CanonicalUUID
    ) throws -> ScreenshotSaveResult {
        try lock.withLock {
            try flow.save(
                absoluteOutputPath: absoluteOutputPath,
                replaceExisting: replaceExisting,
                selectedAtNanoseconds: selectedAtNanoseconds,
                previewFrame: previewFrame,
                currentBinding: currentBinding,
                childActionID: childActionID,
                tempID: tempID
            )
        }
    }
}

struct ProductionGUIScreenshotDeviceBackend: GUIScreenshotDeviceBackend {
    func requestDeviceScreenshot(
        rootActionID: CanonicalUUID,
        childActionID: CanonicalUUID,
        canonicalUDID: CanonicalUDID
    ) throws -> GUIScreenshotPNGArtifact {
        let response = try PulsePhone.bundledGUI().boundDevice(canonicalUDID).screenshot(
            .window(parent: rootActionID), requestID: CanonicalUUID(value: UUID()), actionID: childActionID
        )
        guard response.result["outcome"]?.stringValue == "succeeded" else {
            throw ProductionGUIScreenshotDeviceError.terminal(
                errorCode: response.result["error"]?.objectValue?["code"]?.stringValue
                    ?? "internalFailure"
            )
        }
        guard let artifact = response.artifact else {
            throw RuntimeClientError.invalidResponse
        }
        return try GUIScreenshotPNGArtifact(bytes: artifact.bytes)
    }
}
