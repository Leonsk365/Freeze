// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "LiteShot",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .library(name: "LiteShotLib", targets: ["LiteShotLib"]),
        .executable(name: "Freeze", targets: ["Freeze"])
    ],
    targets: [
        .target(
            name: "LiteShotLib",
            path: "Sources/LiteShotLib",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("CoreImage"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .executableTarget(
            name: "Freeze",
            dependencies: ["LiteShotLib"],
            path: "Sources/LiteShot"
        ),
        .testTarget(
            name: "LiteShotTests",
            dependencies: ["LiteShotLib"],
            path: "Tests/LiteShotTests"
        )
    ]
)
