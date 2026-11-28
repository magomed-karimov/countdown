// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Countdown",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "CountdownCore", targets: ["CountdownCore"]),
        .executable(name: "Countdown", targets: ["Countdown"]),
    ],
    targets: [
        // Pure, Foundation-only logic: formatting, recurrence, selection, queries,
        // notification planning and JSON import/export. Fully unit tested.
        .target(name: "CountdownCore"),
        // The macOS app: SwiftUI + SwiftData + EventKit + UserNotifications + ServiceManagement.
        // Bundle metadata lives in Support/ and is applied by scripts/build-app.sh or the Xcode project.
        .executableTarget(name: "Countdown", dependencies: ["CountdownCore"]),
        .testTarget(name: "CountdownCoreTests", dependencies: ["CountdownCore"]),
        .testTarget(name: "CountdownAppTests", dependencies: ["Countdown", "CountdownCore"]),
    ]
)
