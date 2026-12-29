// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "MacStatus",
    defaultLocalization: "tr",
    platforms: [
        .macOS(.v15)
    ],
    products: [
        .executable(
            name: "MacStatus",
            targets: ["MacStatusApp"]
        )
    ],
    targets: [
        .target(
            name: "CSMC",
            path: "Sources/CSMC",
            publicHeadersPath: "include"
        ),
        .target(
            name: "MacStatusCore",
            dependencies: ["CSMC"],
            path: "Sources/MacStatusCore",
            linkerSettings: [
                .linkedFramework("IOKit")
            ]
        ),
        .executableTarget(
            name: "MacStatusApp",
            dependencies: ["MacStatusCore"],
            path: "Sources/MacStatusApp"
        ),
        .testTarget(
            name: "MacStatusTests",
            dependencies: ["MacStatusCore"],
            path: "Tests/MacStatusTests"
        )
    ],
    swiftLanguageModes: [.v6]
)
