// swift-tools-version:5.9
import PackageDescription

// Run scripts/build-xcframework.sh first: it creates build/SafariAdblockCore.xcframework and
// the generated Swift sources in apple/Generated, which Sources/SafariAdblockCore links to.
//
// SafariAdblockShared holds what every process needs (App Group paths, status types, rule
// placeholder) and does not link the Rust core, so Safari extensions stay small.
// SafariAdblockKit adds the update pipeline and links the core.
let package = Package(
    name: "SafariAdblockKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SafariAdblockShared", targets: ["SafariAdblockShared"]),
        .library(name: "SafariAdblockKit", targets: ["SafariAdblockKit"]),
    ],
    targets: [
        .binaryTarget(
            name: "SafariAdblockCoreFFI",
            path: "../../build/SafariAdblockCore.xcframework"
        ),
        .target(
            name: "SafariAdblockCore",
            dependencies: ["SafariAdblockCoreFFI"]
        ),
        .target(name: "SafariAdblockShared"),
        .target(
            name: "SafariAdblockKit",
            dependencies: ["SafariAdblockShared", "SafariAdblockCore"]
        ),
        .testTarget(
            name: "SafariAdblockKitTests",
            dependencies: ["SafariAdblockKit"]
        ),
    ]
)
