// swift-tools-version: 6.0

import PackageDescription

let package = Package(
    name: "PosturePal",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "PosturePal", targets: ["PosturePal"])
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-testing.git", from: "0.6.0")
    ],
    targets: [
        .executableTarget(
            name: "PosturePal",
            path: "Sources/PosturePal"
        ),
        .testTarget(
            name: "PosturePalTests",
            dependencies: [
                "PosturePal",
                .product(name: "Testing", package: "swift-testing")
            ],
            path: "Tests/PosturePalTests"
        )
    ]
)
