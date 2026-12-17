// swift-tools-version:5.9
import PackageDescription

// Run scripts/build-xcframework.sh first: it creates build/SafariAdblockCore.xcframework and
// the generated Swift sources in apple/Generated, which Sources/SafariAdblockCore links to.
let package = Package(
    name: "CoreSmoke",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "SafariAdblockCore", targets: ["SafariAdblockCore"]),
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
        .testTarget(
            name: "CoreSmokeTests",
            dependencies: ["SafariAdblockCore"]
        ),
    ]
)
