// swift-tools-version: 5.9
import PackageDescription
import AppleProductTypes

let package = Package(
    name: "TouchLab",
    platforms: [.iOS("17.0")],
    products: [
        .iOSApplication(
            name: "TouchLab", targets: ["AppModule"],
            bundleIdentifier: "local.touchlab.ipad",
            displayVersion: "0.2", bundleVersion: "2",
            appIcon: .placeholder(icon: .pencil),
            accentColor: .presetColor(.blue),
            supportedDeviceFamilies: [.pad],
            supportedInterfaceOrientations: [
                .portrait, .landscapeLeft, .landscapeRight,
                .portraitUpsideDown(.when(deviceFamilies: [.pad]))
            ])
    ],
    targets: [.executableTarget(name: "AppModule", path: "Sources")],
    swiftLanguageVersions: [.v5]
)
