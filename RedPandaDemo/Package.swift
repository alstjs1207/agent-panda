// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "RedPandaDemo",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "RedPandaDemo", targets: ["RedPandaDemo"])
    ],
    targets: [
        .executableTarget(
            name: "RedPandaDemo",
            path: "Sources/RedPandaDemo",
            resources: [
                .copy("Resources/Sprites")
            ]
        )
    ]
)
