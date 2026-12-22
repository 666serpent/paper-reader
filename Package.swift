// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "StillReader",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .executable(name: "StillReader", targets: ["StillReader"]),
        .executable(name: "ReaderSmoke", targets: ["ReaderSmoke"]),
        .executable(name: "ReaderChecks", targets: ["ReaderChecks"])
    ],
    dependencies: [.package(path: "Packages/ReadingKit")],
    targets: [
        .executableTarget(name: "StillReader", dependencies: [.product(name: "ReaderCore", package: "ReadingKit"), .product(name: "KokoroCoreML", package: "ReadingKit")], path: "App", exclude: ["Info.plist", "Resources/Assets.xcassets"], resources: [.copy("Resources/Models"), .copy("Resources/Acknowledgements.txt"), .copy("Resources/PrivacyInfo.xcprivacy")]),
        .executableTarget(name: "ReaderSmoke", dependencies: [.product(name: "ReaderCore", package: "ReadingKit"), .product(name: "KokoroCoreML", package: "ReadingKit")], path: "Tools/Smoke"),
        .executableTarget(name: "ReaderChecks", dependencies: [.product(name: "ReaderCore", package: "ReadingKit")], path: "Tools/Checks"),
        .testTarget(name: "ReaderCoreTests", dependencies: ["StillReader", .product(name: "ReaderCore", package: "ReadingKit"), .product(name: "KokoroCoreML", package: "ReadingKit")], path: "Tests", resources: [.copy("Fixtures")])
    ],
    swiftLanguageModes: [.v5]
)
