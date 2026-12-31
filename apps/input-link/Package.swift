// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "InputLink", platforms: [.macOS(.v13)],
    products: [.library(name: "InputLink", targets: ["InputLink"]),
               .library(name: "AccessUI", targets: ["AccessUI"])],
    targets: [.target(name: "AccessUI"), .testTarget(name: "AccessUITests", dependencies: ["AccessUI"]),
              .target(name: "InputLink"), .testTarget(name: "InputLinkTests", dependencies: ["InputLink"])]
)
