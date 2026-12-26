// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "UsageMeter",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        // The engine: 100% headless-testable. Sources B (Claude Code logs) and
        // C (status page) live here, plus the Source A protocol + local-only fallback.
        .library(name: "UsageMeterKit", targets: ["UsageMeterKit"]),
        // Only for the direct download: the status line setup and the update check.
        // The App Store target doesn't link it.
        .library(name: "UsageMeterDirect", targets: ["UsageMeterDirect"]),
        // The menu-bar app: a thin SwiftUI shell over UsageMeterKit.
        .executable(name: "UsageMeter", targets: ["UsageMeter"])
    ],
    targets: [
        .target(
            name: "UsageMeterKit",
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .target(
            name: "UsageMeterDirect",
            dependencies: ["UsageMeterKit"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .executableTarget(
            name: "UsageMeter",
            dependencies: ["UsageMeterKit", "UsageMeterDirect"],
            swiftSettings: [
                // SwiftUI + strict concurrency is fine here; everything UI-facing is
                // @MainActor and the engine is an actor. Keep v6 for consistency.
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "UsageMeterKitTests",
            dependencies: ["UsageMeterKit", "UsageMeterDirect"],
            resources: [
                .copy("Fixtures")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
