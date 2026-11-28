// swift-tools-version:5.9
import PackageDescription

// GallerybeamKit holds everything that is not tied to iOS UI or PhotoKit:
// the HTTP API, auth, range streaming, caches and network detection.
// It builds and tests on macOS and Linux, so it can be checked without Xcode.
let package = Package(
    name: "GallerybeamKit",
    platforms: [.iOS(.v15), .macOS(.v13)],
    products: [
        .library(name: "GallerybeamCore", targets: ["GallerybeamCore"]),
        .library(name: "GallerybeamServer", targets: ["GallerybeamServer"]),
        .executable(name: "gallerybeam-dev", targets: ["GallerybeamDev"]),
    ],
    dependencies: [
        .package(url: "https://github.com/swhitty/FlyingFox.git", .upToNextMinor(from: "0.27.1")),
    ],
    targets: [
        .target(name: "GallerybeamCore"),
        .target(name: "GallerybeamServer", dependencies: [
            "GallerybeamCore",
            .product(name: "FlyingFox", package: "FlyingFox"),
        ]),
        .executableTarget(name: "GallerybeamDev", dependencies: ["GallerybeamServer"]),
        .testTarget(name: "GallerybeamCoreTests", dependencies: ["GallerybeamCore"]),
        .testTarget(name: "GallerybeamServerTests", dependencies: ["GallerybeamServer"]),
    ]
)
