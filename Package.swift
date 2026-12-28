// swift-tools-version:6.1
import PackageDescription

let package = Package(
    name: "toss-bin",
    platforms: [
        .macOS(.v10_15)
    ],
    products: [
        .executable(
            name: "toss-bin",
            targets: ["toss-bin"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/jpsim/Yams.git", from: "6.4.1")
    ],
    targets: [
        .executableTarget(
            name: "toss-bin",
            dependencies: ["TossBinCore"]
        ),
        .target(
            name: "TossBinCore",
            dependencies: ["Yams"]
        ),
        .testTarget(
            name: "TossBinTests",
            dependencies: ["TossBinCore"]
        )
    ]
)
