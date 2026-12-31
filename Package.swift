// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PromptMythmakerUpgrade",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "PromptCore", targets: ["PromptCore"]),
        .executable(name: "PromptMythmaker", targets: ["PromptMythmaker"])
    ],
    targets: [
        .target(name: "PromptCore"),
        .executableTarget(name: "PromptMythmaker", dependencies: ["PromptCore"]),
        .testTarget(name: "PromptCoreTests", dependencies: ["PromptCore"])
    ]
)
