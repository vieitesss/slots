// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How should the welcome window, drag bar, and missing-permission states look?"
import PackageDescription

let package = Package(
  name: "SlotsPermissionPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsPermissionPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
