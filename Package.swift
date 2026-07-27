// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "AppSound",
    platforms: [.macOS("14.2")],
    targets: [
        .target(
            name: "AudioCore",
            path: "Sources/AudioCore"
        ),
        .executableTarget(
            name: "appsound",
            dependencies: ["AudioCore"],
            path: "Sources/appsound"
        ),
        .executableTarget(
            name: "appsoundprobe",
            dependencies: ["AudioCore"],
            path: "Sources/appsoundprobe"
        ),
        .executableTarget(
            name: "AppSoundApp",
            dependencies: ["AudioCore"],
            path: "Sources/AppSoundApp"
        )
    ]
)
