// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InputLink", platforms: [.macOS(.v13)],
    products: [.library(name: "InputLink", targets: ["InputLink"])],
    targets: [.target(name: "InputLink"), .testTarget(name: "InputLinkTests", dependencies: ["InputLink"])]
)
