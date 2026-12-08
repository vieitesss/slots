// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "SlotsKit",
    platforms: [.macOS(.v26)],
    products: [
        .library(name: "SlotsKit", targets: ["SlotsKit"]),
    ],
    targets: [
        .target(name: "SlotsKit"),
        .testTarget(name: "SlotsKitTests", dependencies: ["SlotsKit"]),
    ]
)
