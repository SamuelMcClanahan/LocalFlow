// swift-tools-version: 6.2
import PackageDescription

let v5: [SwiftSetting] = [.swiftLanguageMode(.v5)]

let package = Package(
    name: "LocalFlow",
    platforms: [.macOS(.v15)],
    dependencies: [
        // FluidVoice's fork of FluidAudio: the only one that loads Fluid Speech Pro.
        .package(url: "https://github.com/altic-dev/FluidAudio", revision: "36b301ce3cb0052079e0d7c4f809713d4e7eb956"),
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", exact: "3.33.0"),
        .package(url: "https://github.com/huggingface/swift-transformers", from: "1.4.0"),
    ],
    targets: [
        .target(
            name: "FlowCore",
            dependencies: [
                .product(name: "FluidAudio", package: "FluidAudio"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "Tokenizers", package: "swift-transformers"),
            ],
            swiftSettings: v5),
        .executableTarget(name: "flow-cli", dependencies: ["FlowCore"], swiftSettings: v5),
        .executableTarget(name: "LocalFlow", dependencies: ["FlowCore"], swiftSettings: v5),
        .testTarget(name: "FlowCoreTests", dependencies: ["FlowCore"], swiftSettings: v5),
        .testTarget(name: "LocalFlowTests", dependencies: ["LocalFlow"], swiftSettings: v5),
    ]
)
