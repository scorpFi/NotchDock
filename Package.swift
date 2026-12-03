// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotchDock",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "NotchDock", targets: ["NotchDock"])
    ],
    targets: [
        .executableTarget(
            name: "NotchDock",
            path: "Sources/NotchDock",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("EventKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
