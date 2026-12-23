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
    }
}
