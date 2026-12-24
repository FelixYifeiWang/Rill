// swift-tools-version: 6.0
import PackageDescription

let package = Package(
  name: "Rill",
  platforms: [.macOS(.v15)],
  targets: [
    .executableTarget(name: "Rill"),
    .testTarget(name: "RillTests", dependencies: ["Rill"]),
  ],
  swiftLanguageModes: [.v5]
)
