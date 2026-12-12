// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "YuanpinKit",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "YuanpinCore", targets: ["YuanpinCore"]),
    ],
    targets: [
        // Produced by scripts/fetch-engine.sh from the pinned upstream release.
        .binaryTarget(name: "CMSIMEEngine", path: "Vendor/MSIMEEngine.xcframework"),
        .target(
            name: "YuanpinCore",
            dependencies: ["CMSIMEEngine"],
            linkerSettings: [.linkedLibrary("iconv")]
        ),
        .executableTarget(name: "yuanpin-probe", dependencies: ["YuanpinCore"], path: "Tools/yuanpin-probe"),
        .testTarget(name: "YuanpinCoreTests", dependencies: ["YuanpinCore"]),
    ]
)
