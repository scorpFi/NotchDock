// swift-tools-version: 6.0
import Foundation
import PackageDescription

// build.sh opts into the bundled voice only after validating the complete pack.
// Plain SwiftPM builds use the system voice and need no external binary libraries.
let speechLibDir = ProcessInfo.processInfo.environment["NOTCHDOCK_SPEECH_LIBS"].flatMap { $0.isEmpty ? nil : $0 }
let speechLinkerSettings: [LinkerSetting] = speechLibDir.map { path in
    [.unsafeFlags([
        "-L", path, "-lsherpa-onnx-c-api",
        "-Xlinker", path + "/libonnxruntime.1.24.4.dylib",
        "-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"
    ])]
} ?? []

let package = Package(
    name: "NotchDock",
    platforms: [.macOS(speechLibDir == nil ? "14.0" : "15.5")],
    products: [.executable(name: "NotchDock", targets: ["NotchDock"])],
    targets: [
        .target(
            name: "CSpeechBridge",
            path: "Sources/CSpeechBridge",
            publicHeadersPath: "include"
        ),
        .executableTarget(
            name: "NotchDock",
            dependencies: speechLibDir == nil ? [] : ["CSpeechBridge"],
            path: "Sources/NotchDock",
            swiftSettings: speechLibDir == nil ? [] : [.define("NOTCHDOCK_NEURAL")],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("AVFoundation"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("ServiceManagement")
            ] + speechLinkerSettings
        )
    ]
)
