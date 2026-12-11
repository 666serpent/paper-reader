// swift-tools-version: 6.2
import PackageDescription
let package = Package(
    name: "ReadingKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(name: "ReaderCore", targets: ["ReaderCore"]),
        .library(name: "KokoroCoreML", targets: ["KokoroCoreML"])
    ],
    targets: [
        .target(name: "ZIPFoundation", path: "Vendor/ZIPFoundation/Sources"),
        .target(name: "BARTG2P", path: "Vendor/BARTG2P", resources: [.process("Resources")]),
        .target(name: "KokoroCoreML", dependencies: ["BARTG2P"], path: "Vendor/KokoroCoreML", resources: [.process("Resources")]),
        .target(name: "ReaderCore", dependencies: ["ZIPFoundation"], path: "ReaderCore")
    ],
    swiftLanguageModes: [.v5]
)
