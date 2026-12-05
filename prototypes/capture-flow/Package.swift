// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How should capture, markup, comment, and save look and feel?"
import PackageDescription

let package = Package(
  name: "SlotsCaptureFlowPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsCaptureFlowPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
