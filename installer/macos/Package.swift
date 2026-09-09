// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "JingyanInstaller",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .library(
            name: "JingyanInstallerCore",
            targets: ["JingyanInstallerCore"]
        ),
        .executable(
            name: "JingyanInstallerApp",
            targets: ["JingyanInstallerApp"]
        ),
    ],
    targets: [
        .target(name: "JingyanInstallerCore"),
        .executableTarget(
            name: "JingyanInstallerApp",
            dependencies: ["JingyanInstallerCore"]
        ),
        .testTarget(
            name: "JingyanInstallerCoreTests",
            dependencies: ["JingyanInstallerCore"]
        ),
        .testTarget(
            name: "JingyanInstallerAppTests",
            dependencies: ["JingyanInstallerApp", "JingyanInstallerCore"]
        ),
    ]
)
