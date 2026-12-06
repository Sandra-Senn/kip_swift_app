// swift-tools-version: 6.0
import PackageDescription

/// Test-only code (control plane, test auth provider) is compiled only in
/// debug builds. Release builds must never contain it (see Appendix G).
let testingFlag: [SwiftSetting] = [
    .define("TESTING", .when(configuration: .debug))
]

let package = Package(
    name: "Unhinged",
    platforms: [
        .macOS(.v14),
        .iOS(.v17),
    ],
    products: [
        .library(name: "UnhingedCore", targets: ["UnhingedCore"]),
        .library(name: "RegionKit", targets: ["RegionKit"]),
        .library(name: "ContentFilter", targets: ["ContentFilter"]),
        .executable(name: "Run", targets: ["Run"]),
        .executable(name: "AgentHarness", targets: ["AgentHarness"]),
    ],
    dependencies: [
        .package(url: "https://github.com/vapor/vapor.git", from: "4.122.0"),
        .package(url: "https://github.com/vapor/fluent.git", from: "4.13.0"),
        .package(
            url: "https://github.com/vapor/fluent-postgres-driver.git",
            from: "2.14.0"
        ),
        .package(url: "https://github.com/vapor/jwt.git", from: "5.2.0"),
        .package(url: "https://github.com/apple/swift-crypto.git", from: "5.2.0"),
        // The agent harness talks to the backend over HTTP. async-http-client
        // is already in the graph (Vapor depends on it) and works on Linux CI
        // without the URLSession-on-Linux caveats.
        .package(url: "https://github.com/swift-server/async-http-client.git", from: "1.19.0"),
        // Brought in transitively by async-http-client; named directly so the
        // harness can use ByteBuffer and NIOFoundationCompat for request and
        // response bodies.
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.65.0"),
    ],
    targets: [
        // Shared between iOS app, backend and harness. No server dependencies.
        .target(name: "UnhingedCore"),

        // Region mechanism: km grid, noise, per-user shift, sticky cache.
        .target(
            name: "RegionKit",
            dependencies: [.product(name: "Crypto", package: "swift-crypto")],
            swiftSettings: testingFlag
        ),

        // Text normalisation and restricted-term matching.
        .target(name: "ContentFilter"),

        // Vapor backend.
        .target(
            name: "App",
            dependencies: [
                "UnhingedCore",
                "RegionKit",
                "ContentFilter",
                .product(name: "Vapor", package: "vapor"),
                .product(name: "Fluent", package: "fluent"),
                .product(
                    name: "FluentPostgresDriver",
                    package: "fluent-postgres-driver"
                ),
                .product(name: "JWT", package: "jwt"),
            ],
            swiftSettings: testingFlag
        ),
        .executableTarget(
            name: "Run",
            dependencies: ["App"],
            swiftSettings: testingFlag
        ),

        // Scripted agent users, adversary agents and scenario runner.
        .executableTarget(
            name: "AgentHarness",
            dependencies: [
                "UnhingedCore",
                "RegionKit",
                .product(name: "AsyncHTTPClient", package: "async-http-client"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOFoundationCompat", package: "swift-nio"),
                .product(name: "NIOHTTP1", package: "swift-nio"),
            ]
        ),

        .testTarget(name: "UnhingedCoreTests", dependencies: ["UnhingedCore"]),
        .testTarget(name: "RegionKitTests", dependencies: ["RegionKit"]),
        .testTarget(name: "ContentFilterTests", dependencies: ["ContentFilter"]),
        .testTarget(
            name: "AppTests",
            dependencies: [
                "App",
                "UnhingedCore",
                .product(name: "XCTVapor", package: "vapor"),
                // Auth tests sign their own Apple identity tokens.
                .product(name: "JWT", package: "jwt"),
            ],
            swiftSettings: testingFlag
        ),
        .testTarget(name: "AgentHarnessTests", dependencies: ["AgentHarness"]),
    ]
)
