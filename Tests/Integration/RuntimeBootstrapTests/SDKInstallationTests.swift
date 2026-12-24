import Foundation
import PulsePhoneClientCore
@testable import PulsePhoneSDK
import PulsePhoneSharedDefinitions
import XCTest

/// Only mutate private copies of an already built bundle. No signing, device
/// selection or global installation is required.
final class SDKInstallationTests: XCTestCase {
    private func withCopy(_ body: (URL, URL) throws -> Void) throws {
        guard let path = ProcessInfo.processInfo.environment["PULSEPHONE_SDK_TEST_APP"] else {
            throw XCTSkip("set PULSEPHONE_SDK_TEST_APP to an existing PulsePhone.app")
        }
        let source = URL(fileURLWithPath: path).resolvingSymlinksInPath()
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: root, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: root) }
        let copy = root.appendingPathComponent("PulsePhone.app")
        try fm.copyItem(at: source, to: copy)
        try body(source, copy)
    }

    func testBoundClientRejectsHelperReplacementEvenWithIdenticalBytes() throws {
        try withCopy { source, copy in
            let target = try CanonicalUDID(canonicalString: "SDK-REPLACE-\(UUID().uuidString)")
            for helper in ["PulsePhoneRuntime", "PulsePhoneDirectHelper", "PulsePhoneCoreDeviceHelper"] {
                let phone = try PulsePhone(appURL: copy)
                let path = "Contents/Helpers/" + helper
                let file = copy.appendingPathComponent(path)
                try FileManager.default.moveItem(at: file, to: file.appendingPathExtension("old"))
                try FileManager.default.copyItem(at: source.appendingPathComponent(path), to: file)
                try FileManager.default.removeItem(at: file.appendingPathExtension("old"))
                XCTAssertThrowsError(try phone.client.health(canonicalUDID: target, activation: .existingOnly)) {
                    XCTAssertEqual($0 as? PulsePhoneError, .invalidAppPath, helper)
                }
            }
        }
    }

    func testRejectsHelperLinkedToOtherInstallation() throws {
        try withCopy { source, copy in
            _ = try PulsePhone(appURL: copy)
            let path = "Contents/Helpers/PulsePhoneDirectHelper"
            let file = copy.appendingPathComponent(path)
            try FileManager.default.removeItem(at: file)
            try FileManager.default.createSymbolicLink(at: file, withDestinationURL: source.appendingPathComponent(path))
            XCTAssertThrowsError(try PulsePhone(appURL: copy)) {
                XCTAssertEqual($0 as? PulsePhoneError, .missingDirectHelper)
            }
        }
    }

    func testCatalogMismatchBlocksBindingAndReuse() throws {
        try withCopy { _, copy in
            let phone = try PulsePhone(appURL: copy)
            let target = try CanonicalUDID(canonicalString: "SDK-CATALOG-\(UUID().uuidString)")
            let catalog = copy.appendingPathComponent("Contents/Resources/Registries/command-catalog.v1.json")
            try Data("{}".utf8).write(to: catalog, options: .atomic)
            XCTAssertThrowsError(try PulsePhone(appURL: copy)) {
                let error = $0 as? PulsePhoneError
                XCTAssertTrue(error == .invalidAppPath || error == .incompatibleRuntime)
            }
            XCTAssertThrowsError(try phone.client.health(canonicalUDID: target, activation: .existingOnly)) {
                XCTAssertEqual($0 as? PulsePhoneError, .invalidAppPath)
            }
        }
    }

    func testRejectsRunningPeerOfAnotherInstallationWithoutTakingOver() throws {
        try withCopy { source, copy in
            let owner = try PulsePhone(appURL: source)
            let foreign = try PulsePhone(appURL: copy)
            let target = try CanonicalUDID(canonicalString: "SDK-PEER-\(UUID().uuidString)")
            let first = try owner.client.health(canonicalUDID: target, activation: .ensureRunning)
            defer {
                do {
                    let stop = try owner.client.requestStopIfIdle(canonicalUDID: target)
                    XCTAssertTrue(stop.accepted)
                    XCTAssertTrue(try stop.eofReceipt.waitForEOF())
                } catch { XCTFail("test Runtime cleanup: \(error)") }
            }
            let pid = try XCTUnwrap(first.result["value"]?.objectValue?["pid"]?.numberValue?.requireUInt64())
            for policy in [RuntimeClientActivation.existingOnly, .ensureRunning] {
                XCTAssertThrowsError(try foreign.client.health(canonicalUDID: target, activation: policy)) {
                    XCTAssertEqual($0 as? RuntimeClientError, .incompatibleRuntime)
                }
            }
            let last = try owner.client.health(canonicalUDID: target, activation: .existingOnly)
            XCTAssertEqual(try last.result["value"]?.objectValue?["pid"]?.numberValue?.requireUInt64(), pid)
        }
    }
}
