// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "GearsKit",
    platforms: [.macOS(.v14)],
    products: [.library(name: "GearsKit", targets: ["GearsKit"])],
    targets: [
        .target(name: "GearsKit"),
        .testTarget(name: "GearsKitTests", dependencies: ["GearsKit"]),
    ]
)
