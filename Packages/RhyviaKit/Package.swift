// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "RhyviaKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14),
    ],
    products: [
        .library(name: "RhyviaCore", targets: ["RhyviaCore"]),
        .library(name: "RhyviaDesignSystem", targets: ["RhyviaDesignSystem"]),
        .library(name: "RhyviaNetworking", targets: ["RhyviaNetworking"]),
        .library(name: "RhyviaAuth", targets: ["RhyviaAuth"]),
        .library(name: "RhyviaPersistence", targets: ["RhyviaPersistence"]),
        .library(name: "RhyviaAppShell", targets: ["RhyviaAppShell"]),
    ],
    targets: [
        .target(
            name: "RhyviaCore",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RhyviaDesignSystem",
            dependencies: ["RhyviaCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RhyviaNetworking",
            dependencies: ["RhyviaCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RhyviaAuth",
            dependencies: ["RhyviaCore", "RhyviaNetworking"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RhyviaPersistence",
            dependencies: ["RhyviaCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .target(
            name: "RhyviaAppShell",
            dependencies: ["RhyviaCore", "RhyviaDesignSystem", "RhyviaNetworking", "RhyviaAuth"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "RhyviaCoreTests",
            dependencies: ["RhyviaCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "RhyviaNetworkingTests",
            dependencies: ["RhyviaNetworking", "RhyviaCore"],
            resources: [.copy("Fixtures")],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "RhyviaAuthTests",
            dependencies: ["RhyviaAuth", "RhyviaCore"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "RhyviaAppShellTests",
            dependencies: ["RhyviaAppShell"],
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
