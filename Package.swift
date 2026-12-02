// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NoTouchy",
    platforms: [.macOS(.v13)],
    targets: [
        // Pure decision logic: no AppKit, so it can be checked without permissions or a display.
        .target(name: "NoTouchyCore"),
        .executableTarget(name: "NoTouchy", dependencies: ["NoTouchyCore"]),
        .executableTarget(name: "NoTouchyChecks", dependencies: ["NoTouchyCore"]),
    ]
)
