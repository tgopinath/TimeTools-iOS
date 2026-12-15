// swift-tools-version:5.9
// Time Tools' logic (alarms, timers, time zones, planners), kept free of UI so it can be tested on a Mac with `swift test`.
import PackageDescription

let package = Package(
    name: "TimeToolsCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "TimeToolsCore", targets: ["TimeToolsCore"])],
    targets: [
        .target(name: "TimeToolsCore"),
        .testTarget(name: "TimeToolsCoreTests", dependencies: ["TimeToolsCore"]),
    ]
)
