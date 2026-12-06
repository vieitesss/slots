// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How do you comment on and edit a Shot from the palette?"
import PackageDescription

let package = Package(
  name: "SlotsPaletteCommentPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsPaletteCommentPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
