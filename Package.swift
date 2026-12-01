// swift-tools-version: 6.4

import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "AemiCSV",
    platforms: [
        .iOS(.v18),
        .macOS(.v15),
        .watchOS(.v11),
        .tvOS(.v18),
        .visionOS(.v2),
    ],
    products: [
        .library(
            name: "CSV",
            targets: ["CSV"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/g-cqd/Aemi.git", revision: "cc43d16f858ec46e56cebfdd16f782ba773577e6"),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.5.0"),
        .package(url: "https://github.com/google/swift-benchmark", from: "0.1.2"),
        .package(url: "https://github.com/g-cqd/AemiJSON.git", revision: "6a621cbf668535038373e5f41f7bcb280d168353"),
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "600.0.1"..<"700.0.0"),
    ],
    targets: [
        .target(
            name: "CSV",
            dependencies: [
                "CSVCoderMacros",
                .product(name: "AemiKernel", package: "Aemi"),
                .product(name: "AemiKernels", package: "Aemi"),

                .product(name: "AemiJSON", package: "AemiJSON"),
            ],
            swiftSettings: [
                .strictMemorySafety()
            ]
        ),

        .macro(
            name: "CSVCoderMacros",
            dependencies: [
                .product(name: "AemiMacroSupport", package: "Aemi"),
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxBuilder", package: "swift-syntax"),
            ]
        ),

        .target(
            name: "CSVCoderTestFixtures",
            dependencies: []
        ),

        .testTarget(
            name: "CSVTests",
            dependencies: ["CSV", "CSVCoderTestFixtures"]
        ),
        .testTarget(
            name: "CSVCoderMacrosTests",
            dependencies: [
                "CSVCoderMacros",
                .product(name: "SwiftSyntaxMacrosTestSupport", package: "swift-syntax"),
            ]
        ),

        .executableTarget(
            name: "CSVCoderBenchmarks",
            dependencies: [
                "CSV",
                "CSVCoderTestFixtures",
                .product(name: "Benchmark", package: "swift-benchmark"),
            ]
        ),
    ]
)
