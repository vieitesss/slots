// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "Does the final copy layout paste everywhere?"
import PackageDescription

let package = Package(
  name: "SlotsCopyLayoutPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsCopyLayoutPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
