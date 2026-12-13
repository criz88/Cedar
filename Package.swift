// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CedarKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CedarCore", targets: ["CedarCore"]),
    ],
    targets: [
        // Produced by scripts/fetch-engine.sh from the pinned upstream release.
        .binaryTarget(name: "CMSIMEEngine", path: "Vendor/MSIMEEngine.xcframework"),
        .target(
            name: "CedarCore",
            dependencies: ["CMSIMEEngine"],
            linkerSettings: [.linkedLibrary("iconv")]
        ),
        .executableTarget(name: "cedar-probe", dependencies: ["CedarCore"], path: "Tools/cedar-probe"),
        .testTarget(name: "CedarCoreTests", dependencies: ["CedarCore"]),
    ]
)
