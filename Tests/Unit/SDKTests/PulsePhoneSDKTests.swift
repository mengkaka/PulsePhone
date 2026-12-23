import Foundation
import XCTest
@testable import PulsePhoneSDK

final class PulsePhoneSDKTests: XCTestCase {
    func testExternalHostMustSelectAbsoluteAppPath() {
        XCTAssertThrowsError(try PulsePhone(appPath: "PulsePhone.app")) { error in
            XCTAssertEqual(error as? PulsePhoneSDKError, .invalidAppPath)
        }
    }

    func testNonAppPathFailsClosed() {
        XCTAssertThrowsError(try PulsePhone(appPath: "/tmp/PulsePhone-not-an-app")) { error in
            guard case .appNotFound = error as? PulsePhoneSDKError else {
                return XCTFail("unexpected error: \(error)")
            }
        }
    }

    func testPublicModelsDoNotRequireInternalRuntimeTypes() throws {
        let result = PulsePhoneOperationResult(commandID: "button.home")
        XCTAssertEqual(result.commandID, "button.home")
        XCTAssertEqual(result.commitState, "committed")
        let progress = PulsePhoneProgress(phase: "connecting", fraction: 0.5)
        XCTAssertEqual(progress.fraction, 0.5)
        let screenshot = PulsePhoneScreenshot(
            pngData: Data([0x89, 0x50, 0x4e, 0x47]),
            sha256: String(repeating: "a", count: 64),
            source: "device",
            connectionEpoch: nil
        )
        XCTAssertEqual(screenshot.format, "png")
    }

    func testElementSnapshotPublicProjectionIsStableAndBinarySafe() {
        let snapshot = PulsePhoneElementSnapshot(
            jsonData: Data(#"{"capture":{"sha256":"abc"}}"#.utf8),
            captureSHA256: String(repeating: "a", count: 64),
            pixelWidth: 390,
            pixelHeight: 844,
            snapshotGeneration: 7,
            annotationPNGData: Data([0, 1, 2]),
            annotationSHA256: String(repeating: "b", count: 64)
        )
        XCTAssertEqual(snapshot.pixelWidth, 390)
        XCTAssertEqual(snapshot.pixelHeight, 844)
        XCTAssertEqual(snapshot.snapshotGeneration, 7)
        XCTAssertEqual(snapshot.annotationPNGData, Data([0, 1, 2]))
        XCTAssertEqual(PulsePhoneElementSnapshotFormat.json.rawValue, "json")
        XCTAssertEqual(PulsePhoneElementSnapshotFormat.png.rawValue, "png")
    }

    func testStableSDKErrorCodesIncludeCompatibilityAndTransportBoundaries() {
        XCTAssertEqual(PulsePhoneSDKError.incompatibleRuntime.code, "incompatibleRuntime")
        XCTAssertEqual(PulsePhoneSDKError.transportFailure.code, "transportFailure")
        XCTAssertEqual(PulsePhoneSDKError.protocolViolation.code, "protocolViolation")
        XCTAssertEqual(PulsePhoneSDKError.cancelled(commandID: "element.snapshot").code, "cancelled")
        XCTAssertEqual(PulsePhoneError.invalidAppPath.code, "invalidAppPath")
        XCTAssertEqual(PulsePhoneRotationDirection.left.rawValue, "left")
        XCTAssertEqual(PulsePhoneRotationDirection.right.rawValue, "right")
    }
}
