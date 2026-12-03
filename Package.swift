// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "KeyPilot",
    platforms: [
        .macOS(.v12)
    ],
    products: [
        .executable(name: "KeyPilot", targets: ["KeyPilot"])
    ],
    targets: [
        .executableTarget(
            name: "KeyPilot",
            path: "Sources/KeyPilot"
        ),
        .testTarget(
            name: "KeyPilotTests",
            dependencies: ["KeyPilot"],
            path: "Tests/KeyPilotTests"
        ),
    ]
)
