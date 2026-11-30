// swift-tools-version: 5.9
// Copyright (c) 2026 LanDen Labs - Dennis Lang
import PackageDescription

let package = Package(
    name: "MacWidgetTimer",
    platforms: [.macOS(.v13)],
    targets: [
        // Timer model, scheduling and formatting — no AppKit, unit tested.
        .target(
            name: "TimerCore",
            path: "Sources/TimerCore"
        ),
        .executableTarget(
            name: "MacWidgetTimer",
            dependencies: ["TimerCore"],
            path: "Sources/MacWidgetTimer",
            resources: [.process("Resources")],
            linkerSettings: [
                .linkedFramework("ServiceManagement"),
                .linkedFramework("UserNotifications"),
            ]
        ),
        .testTarget(
            name: "TimerCoreTests",
            dependencies: ["TimerCore"],
            path: "Tests/TimerCoreTests"
        ),
    ]
)
