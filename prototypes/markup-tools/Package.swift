// swift-tools-version: 6.2
// PROTOTYPE: throwaway. Answers "What should the Markup tools look like and how should they behave?" (issue #11)
import PackageDescription

let package = Package(
  name: "SlotsMarkupToolsPrototype",
  platforms: [.macOS(.v26)],
  targets: [
    .executableTarget(name: "SlotsMarkupToolsPrototype", swiftSettings: [.swiftLanguageMode(.v5)])
  ]
)
