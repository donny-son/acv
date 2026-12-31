// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "MonitorOSReceiver",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(name: "Receiver"),
        .testTarget(name: "ReceiverTests", dependencies: ["Receiver"])
    ]
)
