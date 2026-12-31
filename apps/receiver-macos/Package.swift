// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MonitorOSReceiver",
    platforms: [.macOS(.v13)],
    dependencies: [.package(path: "../input-link")],
    targets: [
        .executableTarget(name: "Receiver", dependencies: [.product(name: "AccessUI", package: "input-link"), .product(name: "InputLink", package: "input-link")]),
        .testTarget(name: "ReceiverTests", dependencies: ["Receiver", .product(name: "InputLink", package: "input-link")])
    ]
)
