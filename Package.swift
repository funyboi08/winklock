// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Winklock",
    platforms: [.macOS(.v14)],
    targets: [
        // Thin wrapper around the face engine that ships inside macOS.
        .target(name: "FaceEngine"),
        // Pure decision logic. No camera, no UI, fully testable.
        .target(name: "WinklockCore"),
        // The winking padlock and the lock screen overlay.
        .target(name: "WinklockArt", dependencies: ["WinklockCore"]),
        // The app.
        .executableTarget(name: "Winklock", dependencies: ["FaceEngine", "WinklockCore", "WinklockArt"]),
        // Developer tool: accuracy benchmark and icon rendering. Not shipped.
        .executableTarget(name: "winklock-dev", dependencies: ["FaceEngine", "WinklockCore", "WinklockArt"]),
        .testTarget(name: "WinklockCoreTests", dependencies: ["WinklockCore"]),
    ]
)
