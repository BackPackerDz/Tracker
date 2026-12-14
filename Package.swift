// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "Tracker",
    defaultLocalization: "fr",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "Tracker", targets: ["Tracker"])],
    targets: [
        .target(name: "TrackerCore"),
        .executableTarget(name: "Tracker", dependencies: ["TrackerCore"]),
        .testTarget(name: "TrackerCoreTests", dependencies: ["TrackerCore"]),
        .testTarget(name: "TrackerAppTests", dependencies: ["Tracker", "TrackerCore"])
    ]
)
