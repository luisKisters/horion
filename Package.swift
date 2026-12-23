// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Horion",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "Horion", targets: ["HorionApp"]),
        .library(name: "HorionKit", targets: ["HorionKit"]),
    ],
    targets: [
        .target(name: "HorionKit"),
        // The whole app as a library, so the tests and the harness can link it.
        .target(
            name: "Horion",
            dependencies: ["HorionKit"],
            resources: [.copy("Resources/Fonts")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .executableTarget(name: "HorionApp", dependencies: ["Horion"], swiftSettings: [.swiftLanguageMode(.v5)]),
        // Off-screen pictures and the speed check (scripts/app.sh). Never in the app bundle.
        .executableTarget(name: "HorionHarness", dependencies: ["Horion", "HorionKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
        .testTarget(name: "HorionKitTests", dependencies: ["HorionKit"], resources: [.copy("Fixtures")]),
        .testTarget(name: "HorionTests", dependencies: ["Horion", "HorionKit"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
