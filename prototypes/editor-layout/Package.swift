// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "How should the editor be laid out and sized?"
import PackageDescription

let package = Package(
  name: "SlotsEditorLayoutPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsEditorLayoutPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
