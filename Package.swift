// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Xena",
    platforms: [
        .macOS("14.4")
    ],
    products: [
        .executable(
            name: "Xena",
            targets: ["Xena"]
        )
    ],
    dependencies: [
        // Qwen4-MoE support (mlx-swift-lm #870), pending a tagged release.
        .package(url: "https://github.com/ml-explore/mlx-swift-lm", revision: "e8f14d65ad046ad0bc883cb19d7ab465caab5864"),
        .package(url: "https://github.com/huggingface/swift-transformers.git", from: "1.4.0"),
        .package(url: "https://github.com/huggingface/swift-huggingface.git", from: "1.0.2"),
        .package(url: "https://github.com/Neywa-Labs/mlx-audio-swift.git", revision: "ea001a1087a813abd1d73d7267fb9f807bddb319"),
        .package(url: "https://github.com/argmaxinc/WhisperKit", from: "1.1.1"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.12.1"),
        .package(url: "https://github.com/google/GTMAppAuth", from: "6.1.0"),
        .package(url: "https://github.com/openid/AppAuth-iOS.git", from: "3.1.0"),
        .package(url: "https://github.com/MacPaw/OpenAI", from: "0.6.1"),
        .package(url: "https://github.com/jamesrochabrun/SwiftAnthropic", from: "2.2.0")
    ],
    targets: [
        .target(
            name: "CSQLiteVec",
            path: "Sources/CSQLiteVec",
            publicHeadersPath: "include",
            cSettings: [
                .define("SQLITE_CORE"),
                .define("SQLITE_VEC_STATIC")
            ]
        ),
        .executableTarget(
            name: "Xena",
            dependencies: [
                "CSQLiteVec",
                .product(name: "HuggingFace", package: "swift-huggingface"),
                .product(name: "Transformers", package: "swift-transformers"),
                .product(name: "MLXLLM", package: "mlx-swift-lm"),
                .product(name: "MLXHuggingFace", package: "mlx-swift-lm"),
                .product(name: "MLXVLM", package: "mlx-swift-lm"),
                .product(name: "MLXEmbedders", package: "mlx-swift-lm"),
                .product(name: "MLXLMCommon", package: "mlx-swift-lm"),
                .product(name: "WhisperKit", package: "WhisperKit"),
                .product(name: "GRDB", package: "GRDB.swift"),
                .product(name: "GTMAppAuth", package: "GTMAppAuth"),
                .product(name: "AppAuth", package: "AppAuth-iOS"),
                .product(name: "OpenAI", package: "OpenAI"),
                .product(name: "SwiftAnthropic", package: "SwiftAnthropic"),
                .product(name: "MLXAudioTTS", package: "mlx-audio-swift"),
                .product(name: "MLXAudioSTT", package: "mlx-audio-swift"),
                .product(name: "MLXAudioCore", package: "mlx-audio-swift"),
                .product(name: "MLXAudioCodecs", package: "mlx-audio-swift")
            ],
            exclude: [
                "Xena.entitlements",
                "Info.plist"
            ]
        ),
        .testTarget(
            name: "XenaTests",
            dependencies: ["Xena"],
            exclude: ["Resources"]
        )
    ]
)
