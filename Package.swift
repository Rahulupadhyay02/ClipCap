// swift-tools-version:5.9
//
//  ClipCap — a native, open-source, Windows-style clipboard history manager for macOS.
//  Open `Package.swift` in Xcode, or run `./scripts/build-app.sh` to produce ClipCap.app.
//

import PackageDescription

let package = Package(
    name: "ClipCap",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(name: "ClipCap", targets: ["ClipCap"])
    ],
    dependencies: [
        // Indexed local SQLite storage for clip history and pins.
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0"),
        // Open-source in-app updater (dormant until a public EdDSA key is configured).
        .package(url: "https://github.com/sparkle-project/Sparkle.git", from: "2.6.0"),
    ],
    targets: [
        // Platform logic with no UI: models, storage, capture, privacy rules.
        .target(
            name: "ClipCapCore",
            dependencies: [
                .product(name: "GRDB", package: "GRDB.swift")
            ],
            path: "Sources/ClipCapCore"
        ),
        // The menu-bar app: floating panel, global hotkey, auto-paste, settings.
        .executableTarget(
            name: "ClipCap",
            dependencies: [
                "ClipCapCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/ClipCap",
            linkerSettings: [
                // Sparkle.framework is embedded in ClipCap.app/Contents/Frameworks.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])
            ]
        ),
        .testTarget(
            name: "ClipCapTests",
            dependencies: [
                "ClipCapCore",
                .product(name: "GRDB", package: "GRDB.swift"),
            ],
            path: "Tests/ClipCapTests"
        ),
    ]
)
