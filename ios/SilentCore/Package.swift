// swift-tools-version:5.9
import PackageDescription

// The recognizer without any iPhone parts, so `swift test` can check it on a Mac.
// The app compiles the same source folder directly (see ios/project.yml).
let package = Package(
    name: "SilentCore",
    platforms: [.macOS(.v13), .iOS(.v17)],
    targets: [
        .target(name: "SilentCore"),
        .testTarget(name: "SilentCoreTests", dependencies: ["SilentCore"], resources: [.copy("Fixtures")]),
    ]
)
