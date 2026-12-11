// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DataCap",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        .executable(name: "DataCapMac", targets: ["DataCapMac"]),
        .library(name: "DataCapCore", targets: ["DataCapCore"]),
    ],
    targets: [
        .target(name: "DataCapCore"),
        .executableTarget(name: "DataCapMac", dependencies: ["DataCapCore"]),
    ]
)
