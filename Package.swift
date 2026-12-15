// swift-tools-version: 6.0
import Foundation
import PackageDescription

let packageDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
let speechLibDir = ProcessInfo.processInfo.environment["NOTCHDOCK_SPEECH_LIBS"] ?? packageDir
    .deletingLastPathComponent()
    .appendingPathComponent("Clear English/.speech-assets/sherpa-onnx-v1.13.3-osx-arm64-shared-lib/lib")
    .path

let package = Package(
    name: "NotchDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchDock", targets: ["NotchDock"])
    ],
    targets: [
        .target(
            name: "CSpeechBridge",
            path: "Sources/CSpeechBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "NotchDock",
            dependencies: ["CSpeechBridge"],
            path: "Sources/NotchDock",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("ServiceManagement"),
                .unsafeFlags([
                    "-L", speechLibDir,
                    "-lsherpa-onnx-c-api",
                    "-Xlinker", speechLibDir + "/libonnxruntime.1.24.4.dylib",
                    "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"
                ])
            ]
        )
    ]
)
