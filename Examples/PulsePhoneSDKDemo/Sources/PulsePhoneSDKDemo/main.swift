import Foundation
import PulsePhoneSDK

@main
struct PulsePhoneSDKDemo {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard let appPath = arguments.first, arguments.count <= 3,
                  arguments.count < 3 || ["--home", "--cold-live-home"].contains(arguments[2]) else {
                throw DemoError.usage
            }
            let phone = try PulsePhone(appPath: appPath)
            print("PulsePhone \(phone.identity.shortVersion) (\(phone.identity.build))")
            let devices = try await phone.devices()
            print("devices=\(devices.count)")
            guard let udid = arguments.dropFirst().first else { return }
            let device = try await phone.device(udid: udid)
            let info = try await device.info()
            print("iOS \(info.osVersion) (\(info.osBuild))")
            guard arguments.count == 3 else { return }
            if arguments[2] == "--cold-live-home" {
                try await coldLiveHome(device)
            } else {
                let result = try await device.home()
                print("\(result.commandID):\(result.disposition)")
            }
        } catch DemoError.usage {
            fputs("usage: PulsePhoneSDKDemo /Applications/PulsePhone.app [canonical-udid [--home|--cold-live-home]]\n", stderr)
            exit(2)
        } catch let error as PulsePhoneError {
            fputs("SDK error: \(error.code), runtimeMayContinue=\(error.runtimeMayContinue)\n", stderr)
            exit(1)
        } catch {
            fputs("PulsePhoneSDKDemo: \(error)\n", stderr)
            exit(1)
        }
    }

    // Only for an isolated test target. Do not stop a pre-existing Runtime.
    static func coldLiveHome(_ device: PulsePhoneDevice) async throws {
        guard try await device.runtimeStatus() == nil else { throw DemoError.runtimeAlreadyRunning }
        print("runtime=absent")
        let session = try await device.openSession()
        print("session=open")
        do {
            let attachment = try session.attach()
            print("attached epoch=\(attachment.connectionEpoch)")
            let result = try session.perform(.home)
            print("\(result.commandID):\(result.disposition) commit=\(result.commitState)")
        } catch {
            let original = error
            do { try session.close() } catch { fputs("session cleanup failed\n", stderr) }
            throw original
        }
        try session.close()
        print("session=closed")
        let stop = try await device.stopRuntimeIfIdle()
        guard try await device.runtimeStatus() == nil else { throw DemoError.runtimeStillRunning }
        print("stop=\(stop.disposition) runtime=absent")
    }
}

enum DemoError: Error { case usage, runtimeAlreadyRunning, runtimeStillRunning }
