// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Headroom",
    platforms: [.macOS("14.0")],
    targets: [
        .target(name: "HeadroomCore", path: "Sources/HeadroomCore"),
        .executableTarget(name: "headroom", dependencies: ["HeadroomCore"], path: "Sources/headroom"),
        .executableTarget(name: "headroom-fan", dependencies: ["HeadroomCore"], path: "Sources/headroom-fan"),
        .executableTarget(name: "HeadroomApp", dependencies: ["HeadroomCore"], path: "Sources/HeadroomApp"),
        .testTarget(name: "HeadroomCoreTests", dependencies: ["HeadroomCore"], path: "Tests/HeadroomCoreTests"),
    ]
)
