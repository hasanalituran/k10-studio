// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "K10Battery",
    platforms: [.macOS(.v15)],
    products: [
        .library(name: "K10BatteryCore", targets: ["K10BatteryCore"]),
        .executable(name: "K10Battery", targets: ["K10Battery"]),
    ],
    dependencies: [
        .package(url: "https://github.com/anomalyco/tear", from: "0.4.0"),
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
        .testTarget(
            name: "K10BatteryCoreTests",
            dependencies: [
                "K10BatteryCore",
                .product(name: "TearPBT", package: "tear"),
            ]
        ),
    ],
    swiftLanguageModes: [.v5]
)
