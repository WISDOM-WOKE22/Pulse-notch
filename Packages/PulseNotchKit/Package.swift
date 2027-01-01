// swift-tools-version: 6.0
// PulseNotchKit: every PulseNotch module lives here as its own target.
// Rule (BUILD_PLAN.md §2): feature modules never import each other. They talk to the shell only
// through `Activity` values (PNCore) and `SettingsStore`.

import PackageDescription

let settings: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
]

let package = Package(
    name: "PulseNotchKit",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "PNCore", targets: ["PNCore"]),
        .library(name: "PNDesign", targets: ["PNDesign"]),
        .library(name: "PNProtocol", targets: ["PNProtocol"]),
        .library(name: "PNShell", targets: ["PNShell"]),
        .library(name: "PNSystem", targets: ["PNSystem"]),
        .library(name: "PNDevices", targets: ["PNDevices"]),
        .library(name: "PNMedia", targets: ["PNMedia"]),
        .library(name: "PNAgents", targets: ["PNAgents"]),
        .library(name: "PNCommands", targets: ["PNCommands"]),
        .library(name: "PNCalendar", targets: ["PNCalendar"]),
        .library(name: "PNSettings", targets: ["PNSettings"]),
        .library(name: "PNTestSupport", targets: ["PNTestSupport"]),
        .executable(name: "pulsenotch-hook", targets: ["pulsenotch-hook"]),
        .executable(name: "pn", targets: ["pn"]),
        .executable(name: "pulsenotch-mcp", targets: ["pulsenotch-mcp"]),
        .executable(name: "pn-diagnose", targets: ["pn-diagnose"]),
    ],
    targets: [
        // Foundations
        .target(name: "PNCore", swiftSettings: settings),
        .target(name: "PNDesign", dependencies: ["PNCore"], swiftSettings: settings),
        .target(name: "PNProtocol", swiftSettings: settings),

        // Shell (renders) and feature modules (publish activities)
        .target(name: "PNShell", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNSystem", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNDevices", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNMedia", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNAgents", dependencies: ["PNCore", "PNProtocol", "PNDesign"], swiftSettings: settings),
        .target(name: "PNCommands", dependencies: ["PNCore", "PNProtocol", "PNDesign"], swiftSettings: settings),
        .target(name: "PNCalendar", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNSettings", dependencies: ["PNCore", "PNDesign"], swiftSettings: settings),
        .target(name: "PNTestSupport", dependencies: ["PNCore"], swiftSettings: settings),

        // Command-line tools
        .executableTarget(name: "pulsenotch-hook", dependencies: ["PNProtocol"], swiftSettings: settings),
        .executableTarget(name: "pn", dependencies: ["PNProtocol"], swiftSettings: settings),
        .executableTarget(name: "pulsenotch-mcp", dependencies: ["PNProtocol"], swiftSettings: settings),
        .executableTarget(
            name: "pn-diagnose",
            dependencies: ["PNShell", "PNSystem", "PNDevices"],
            exclude: ["Info.plist"],
            swiftSettings: settings,
            // Embeds an Info.plist so macOS can show permission prompts (Bluetooth) for this CLI.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-sectcreate", "-Xlinker", "__TEXT",
                                           "-Xlinker", "__info_plist", "-Xlinker", "Sources/pn-diagnose/Info.plist"])]
        ),

        // Tests
        .testTarget(name: "PNCoreTests", dependencies: ["PNCore", "PNTestSupport"], swiftSettings: settings),
        .testTarget(name: "PNDesignTests", dependencies: ["PNDesign"], swiftSettings: settings),
        .testTarget(name: "PNShellTests", dependencies: ["PNShell"], swiftSettings: settings),
        .testTarget(name: "PNProtocolTests", dependencies: ["PNProtocol"], swiftSettings: settings),
        .testTarget(name: "PNSystemTests", dependencies: ["PNSystem"], swiftSettings: settings),
        .testTarget(name: "PNAgentsTests", dependencies: ["PNAgents", "PNProtocol", "PNCore", "PNTestSupport"],
                    resources: [.copy("Fixtures")], swiftSettings: settings),
        .testTarget(name: "PNMediaTests", dependencies: ["PNMedia", "PNCore"],
                    resources: [.copy("Fixtures")], swiftSettings: settings),
        .testTarget(name: "PNDevicesTests", dependencies: ["PNDevices", "PNCore"], swiftSettings: settings),
        .testTarget(name: "PNCalendarTests", dependencies: ["PNCalendar", "PNCore"], swiftSettings: settings),
        .testTarget(name: "PNSettingsTests", dependencies: ["PNSettings", "PNCore"], swiftSettings: settings),
    ]
)
