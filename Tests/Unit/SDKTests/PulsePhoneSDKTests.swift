import Foundation
import XCTest
@testable import PulsePhoneSDK

final class PulsePhoneSDKTests: XCTestCase {
    func testRejectsWrongIdentityAndExecutableSubstitutionBeforeDiscovery() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bundle = root.appendingPathComponent("PulsePhone.app")
        let contents = bundle.appendingPathComponent("Contents")
        let runtime = contents.appendingPathComponent("Helpers/PulsePhoneRuntime")
        defer { try? fm.removeItem(at: root) }
        for sub in ["MacOS", "Helpers", "Resources", "_CodeSignature"] {
            try fm.createDirectory(at: contents.appendingPathComponent(sub), withIntermediateDirectories: true)
        }
        func install(_ name: String) throws {
            try fm.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: contents.appendingPathComponent(name))
        }
        try install("MacOS/PulsePhone")
        func expect(_ expected: PulsePhoneError) {
            XCTAssertThrowsError(try PulsePhone(appURL: bundle)) { XCTAssertEqual($0 as? PulsePhoneError, expected) }
        }
        expect(.missingRuntime)
        try fm.createSymbolicLink(atPath: runtime.path, withDestinationPath: "/usr/bin/true")
        expect(.missingRuntime)
        try fm.removeItem(at: runtime)
        try install("Helpers/PulsePhoneRuntime")
        for id in ["wrong", "com.pulsephone.PulsePhone"] {
            let fields = ["CFBundleIdentifier": id, "CFBundleExecutable": "PulsePhone",
                          "CFBundleShortVersionString": "1", "CFBundleVersion": "1"]
            try PropertyListSerialization.data(fromPropertyList: fields, format: .xml, options: 0)
                .write(to: contents.appendingPathComponent("Info.plist"))
            if id == "wrong" { expect(.incompatibleApp(identifier: id, version: "1")) }
        }
        expect(.missingDirectHelper)
        try install("Helpers/PulsePhoneDirectHelper")
        try install("Helpers/PulsePhoneCoreDeviceHelper")
        try Data().write(to: contents.appendingPathComponent("_CodeSignature/CodeResources"))
        expect(.invalidAppPath)
    }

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
