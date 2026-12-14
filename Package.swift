// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "TaskSwitcher",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "TaskSwitcher", targets: ["TaskSwitcher"]),
    ],
    targets: [
        // Pure, permission-free logic: selection state machine, layout math, key mapping, MRU.
        .target(name: "SwitcherCore"),
        // The menu-bar app: event tap, Accessibility window inventory, ScreenCaptureKit previews, AppKit UI.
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
