// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "AIRam",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "AIRamCore", targets: ["AIRamCore"]),
        .executable(name: "AIRamApp", targets: ["AIRamApp"]),
        .executable(name: "ai-ram", targets: ["AIRamCLI"])
    ],
    dependencies: [],
    targets: [
        .target(
            name: "AIRamCore",
            dependencies: [],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("CryptoKit"),
                .linkedLibrary("sqlite3")
            ]
        ),
        .executableTarget(
            name: "AIRamApp",
            dependencies: ["AIRamCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("UserNotifications")
            ]
        ),
        .executableTarget(
            name: "AIRamCLI",
            dependencies: ["AIRamCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        ),
        .testTarget(
            name: "AIRamCoreTests",
            dependencies: ["AIRamCore"],
            swiftSettings: [
                .swiftLanguageMode(.v6)
            ]
        )
    ]
)
