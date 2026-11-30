// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "PAT",
    platforms: [
        .macOS(.v13),
    ],
    products: [
        .executable(name: "PAT", targets: ["PAT"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(
            name: "CSQLite",
            path: "Sources/CSQLite",
            publicHeadersPath: "include",
            cSettings: [
                .define("NDEBUG"),
            ],
            linkerSettings: [
                .linkedLibrary("crypto", .when(platforms: [.linux])),
                .linkedFramework("Security", .when(platforms: [.macOS])),
            ]
        ),
        .target(
            name: "PATCore",
            dependencies: ["CSQLite"]
        ),
        .executableTarget(
            name: "PAT",
            dependencies: [
                "PATCore",
                .product(name: "Sparkle", package: "Sparkle", condition: .when(platforms: [.macOS])),
            ],
            swiftSettings: [
                .define("DEBUG", .when(configuration: .debug)),
            ]
        ),
        .testTarget(
            name: "PATCoreTests",
            dependencies: ["PATCore"]
        ),
    ]
)
