// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PulsePhoneSDKDemo",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(name: "PulsePhone", path: "../.."),
    ],
    targets: [
        .executableTarget(
            name: "PulsePhoneSDKDemo",
            dependencies: [
                .product(name: "PulsePhoneSDK", package: "PulsePhone"),
            ]
        ),
    ]
)
