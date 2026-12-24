import Darwin
import Foundation
import PulsePhoneClientCore
import PulsePhoneCommandCatalog
import PulsePhoneCommandPlanner
import PulsePhoneHostPaths
import Security

/// The explicitly selected app is the trust root (including for local ad-hoc
/// builds). A valid seal is an integrity check, not a distribution attestation.
struct InstalledApplication: Sendable {
    private struct FileIdentity: Equatable, Sendable {
        let path: String
        let device: dev_t
        let inode: ino_t
        let seconds: Int
        let nanoseconds: Int

        init(_ url: URL) throws {
            path = url.path
            var info = stat()
            guard lstat(path, &info) == 0, (try? POSIXHostPathSystem().realPath(path)) == path,
                  info.st_mode & S_IFMT == S_IFREG else { throw PulsePhoneError.invalidAppPath }
            device = info.st_dev
            inode = info.st_ino
            seconds = info.st_ctimespec.tv_sec
            nanoseconds = info.st_ctimespec.tv_nsec
        }
    }

    private let files: [FileIdentity]

    init(_ app: CanonicalAppPath) throws {
        let contents = app.bundleURL.appendingPathComponent("Contents")
        let helpers = BundledHelperExecutableSet(resourcesURL: app.resourcesURL)
        let direct = helpers.directExecutableURL
        let core = helpers.coreDeviceExecutableURL
        guard PulsePhone.isExecutableRegularFile(direct) else { throw PulsePhoneError.missingDirectHelper }
        guard (try? POSIXHostPathSystem().realPath(app.resourcesURL.path)) == app.resourcesURL.path,
              helpers.helpersURL.path == contents.appendingPathComponent("Helpers").path,
              PulsePhone.isExecutableRegularFile(core) else { throw PulsePhoneError.invalidAppPath }
        files = try [contents.appendingPathComponent("Info.plist"), contents.appendingPathComponent("MacOS/PulsePhone"),
                     contents.appendingPathComponent("Helpers/PulsePhoneRuntime"), direct, core,
                     contents.appendingPathComponent("_CodeSignature/CodeResources"),
                     app.resourcesURL.appendingPathComponent(CommandCatalog.registryRelativePath),
                     app.resourcesURL.appendingPathComponent(ExecutionProfileCatalog.preparationRegistryRelativePath),
                     app.resourcesURL.appendingPathComponent(ExecutionProfileCatalog.standardErrorRegistryRelativePath)]
            .map(FileIdentity.init)
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app.bundleURL as CFURL, [], &code) == errSecSuccess,
              let code, SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess
        else { throw PulsePhoneError.invalidAppPath }
        guard let catalog = try? ExecutionCatalogIdentity.load(repositoryRoot: app.resourcesURL,
                                                               plannerContract: PlannerContractVersion.identity()),
              catalog.executionCatalogHash == ProductionRuntimeContractIdentity.executionCatalogHash
        else { throw PulsePhoneError.incompatibleRuntime }
        try validate()
    }

    func validate() throws {
        for file in files {
            guard try FileIdentity(URL(fileURLWithPath: file.path)) == file else { throw PulsePhoneError.invalidAppPath }
        }
    }
}
