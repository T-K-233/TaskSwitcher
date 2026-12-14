// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TaskSwitcher",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TaskSwitcher", targets: ["TaskSwitcher"]),
    ],
    targets: [

        .target(name: "SwitcherCore"),

        .executableTarget(
            name: "TaskSwitcher",
            dependencies: ["SwitcherCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement"),
                .linkedFramework("SwiftUI"),
            ]
        ),
        .testTarget(name: "SwitcherCoreTests", dependencies: ["SwitcherCore"]),
    ]
)
