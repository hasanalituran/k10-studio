// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "K10Battery",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "K10BatteryCore", targets: ["K10BatteryCore"]),
        .executable(name: "K10Battery", targets: ["K10Battery"]),
    ],
    targets: [
        .target(name: "K10BatteryCore"),
        .executableTarget(
            name: "K10Battery",
            dependencies: ["K10BatteryCore"],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("IOKit"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(name: "K10BatteryCoreTests", dependencies: ["K10BatteryCore"]),
    ]
)
