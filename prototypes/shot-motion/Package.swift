// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How should the Shot move between capture, Preview, and editor?"
import PackageDescription

let package = Package(
  name: "SlotsShotMotionPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsShotMotionPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
