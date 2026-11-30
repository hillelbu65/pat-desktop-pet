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
                .linkedLibrary("commonCrypto", .when(platforms: [.macOS])),
                .linkedFramework("Security", .when(platforms: [.macOS])),
            ]
        ),
        .target(
            name: "PATCore",
            dependencies: ["CSQLite"]
        ),
        .executableTarget(
            name: "PAT",
            dependencies: ["PATCore"],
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
