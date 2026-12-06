// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How should the menu bar icon and slot browser look and feel?"
import PackageDescription

let package = Package(
  name: "SlotsBrowserPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsBrowserPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
