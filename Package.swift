// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sketchink",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "Sketchink", targets: ["Sketchink"])
    ],
    targets: [
        .executableTarget(
            name: "Sketchink",
            path: "Sources/Sketchink",
            swiftSettings: [
                .swiftLanguageMode(.v5)
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Carbon"),
                .linkedFramework("Network"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("UniformTypeIdentifiers")
            ]
        )
    ]
)
