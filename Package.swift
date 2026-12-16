// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Scrub",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "scrub", targets: ["scrub"])],
    targets: [
        .target(name: "ScrubKit"),
        .executableTarget(name: "scrub", dependencies: ["ScrubKit"]),
        .testTarget(name: "ScrubKitTests", dependencies: ["ScrubKit"]),
    ]
)
