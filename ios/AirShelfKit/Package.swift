// swift-tools-version:5.9
import PackageDescription

// AirShelfKit holds everything that is not tied to iOS UI or PhotoKit:
// the HTTP API, auth, range streaming, caches and network detection.
// It builds and tests on macOS and Linux, so it can be checked without Xcode.
let package = Package(
    name: "AirShelfKit",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "AirShelfCore", targets: ["AirShelfCore"]),
        .library(name: "AirShelfServer", targets: ["AirShelfServer"]),
        .executable(name: "airshelf-dev", targets: ["AirShelfDev"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swhitty/FlyingFox.git", .upToNextMinor(from: "0.27.1")),
    ],
    targets: [
        .target(name: "AirShelfCore"),
        .target(name: "AirShelfServer", dependencies: [
            "AirShelfCore",
            .product(name: "FlyingFox", package: "FlyingFox"),
        ]),
        .executableTarget(name: "AirShelfDev", dependencies: ["AirShelfServer"]),
        .testTarget(name: "AirShelfCoreTests", dependencies: ["AirShelfCore"]),
        .testTarget(name: "AirShelfServerTests", dependencies: ["AirShelfServer"]),
    ]
)
