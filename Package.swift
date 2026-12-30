// swift-tools-version:5.9
// Only for running the logic tests (`swift test`). The app itself is RETripper.xcodeproj.
import PackageDescription

let package = Package(
    name: "PodCore",
    targets: [
        .target(name: "PodCore", path: "PodCore"),
        .testTarget(name: "PodCoreTests", dependencies: ["PodCore"], path: "Tests/PodCoreTests"),
    ]
)
