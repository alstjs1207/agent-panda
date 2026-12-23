// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "AgentDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "AgentDock", targets: ["AgentDock"])
    ],
    targets: [
        .executableTarget(
            name: "AgentDock",
            path: "Sources/AgentDock"
        ),
        .testTarget(name: "AgentDockTests", dependencies: ["AgentDock"])
    ]
)
