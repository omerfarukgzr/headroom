// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Sira",
    platforms: [.macOS("14.0")],
    targets: [
        .target(name: "SiraCore", path: "Sources/SiraCore"),
        .executableTarget(name: "sira", dependencies: ["SiraCore"], path: "Sources/sira"),
        .executableTarget(name: "sira-fan", dependencies: ["SiraCore"], path: "Sources/sira-fan"),
        .executableTarget(name: "SiraApp", dependencies: ["SiraCore"], path: "Sources/SiraApp"),
        .testTarget(name: "SiraCoreTests", dependencies: ["SiraCore"], path: "Tests/SiraCoreTests"),
    ]
)
