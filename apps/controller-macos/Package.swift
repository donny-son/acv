// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MonitorOSController",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "monitoros-controller",
            targets: ["MonitorOSController"]
        )
    ],
    dependencies: [.package(path: "../input-link")],
    targets: [
        .executableTarget(
            name: "MonitorOSController",
            dependencies: [.product(name: "InputLink", package: "input-link"), .product(name: "AccessUI", package: "input-link")],
            path: "Sources/MonitorOSController",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
