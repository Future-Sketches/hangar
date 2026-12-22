// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "AeroSpaceCompanion",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CompanionCore", targets: ["CompanionCore"]),
        .executable(name: "Hangar", targets: ["Hangar"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.7.0"),
    ],
    targets: [
        .target(name: "CompanionCore"),
        .executableTarget(
            name: "Hangar",
            dependencies: [
                "CompanionCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/Companion",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-weak_framework", "-Xlinker", "Sparkle"]),
            ]
        ),
        .executableTarget(
            name: "ReleaseHelper",
            dependencies: ["CompanionCore"],
            path: "Sources/ReleaseHelper"
        ),
        .testTarget(
            name: "CompanionCoreTests",
            dependencies: ["CompanionCore"],
            resources: [.copy("Fixtures")]
        ),
    ]
)
