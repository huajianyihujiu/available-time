// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "AvailableTime",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "AvailableTime", targets: ["AvailableTime"])],
    targets: [
        .target(name: "AvailableTimeCore"),
        .executableTarget(name: "AvailableTime", dependencies: ["AvailableTimeCore"]),
        .testTarget(name: "AvailableTimeCoreTests", dependencies: ["AvailableTimeCore"])
    ],
    swiftLanguageModes: [.v5]
)
