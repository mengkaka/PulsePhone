import Foundation
import PulsePhoneSDK

@main
struct PulsePhoneSDKDemo {
    static func main() async {
        do {
            let arguments = Array(CommandLine.arguments.dropFirst())
            guard let appPath = arguments.first else {
                throw DemoError.usage
            }
            let phone = try PulsePhone(appPath: appPath)
            print("PulsePhone \(phone.identity.shortVersion) (\(phone.identity.build))")
            let devices = try await phone.devices()
            print("devices=\(devices.count)")
            guard let udid = arguments.dropFirst().first else { return }
            let device = try await phone.device(udid: udid)
            let info = try await device.info()
            print("\(info.udid) \(info.name ?? "unknown") iOS \(info.osVersion) (\(info.osBuild))")
            let result = try await device.home()
            print("\(result.commandID):\(result.disposition)")
        } catch DemoError.usage {
            fputs("usage: PulsePhoneSDKDemo /Applications/PulsePhone.app [canonical-udid]\n", stderr)
            exit(2)
        } catch {
            fputs("PulsePhoneSDKDemo: \(error)\n", stderr)
            exit(1)
        }
    }
}

enum DemoError: Error { case usage }
