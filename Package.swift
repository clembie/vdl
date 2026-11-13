// swift-tools-version:6.0
import PackageDescription

// /regex/ literals; Swift 6 language mode has them on by default.
let regex: [SwiftSetting] = [.enableUpcomingFeature("BareSlashRegexLiterals")]

let package = Package(
    name: "VDL",
    platforms: [.macOS(.v14)],
    targets: [
        // UI-free logic ported from bin/vdl: yt-dlp arguments, player-client
        // retries, error classification, batch files, transcripts, and running
        // yt-dlp with progress.
        .target(name: "VDLCore", swiftSettings: regex),
        // The SwiftUI app: link field, download queue, settings.
        .executableTarget(name: "VDLApp", dependencies: ["VDLCore"], swiftSettings: regex),
        // Includes parity tests that run bin/vdl and VDLCore against the same
        // stub yt-dlp (tests/stub) and compare the argv each one builds.
        .testTarget(name: "VDLCoreTests", dependencies: ["VDLCore"], path: "tests/VDLCoreTests",
                    swiftSettings: regex),
    ],
    swiftLanguageModes: [.v5]
)
