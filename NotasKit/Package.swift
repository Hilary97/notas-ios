// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotasKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "NotasCore", targets: ["NotasCore"])
    ],
    targets: [
        .target(name: "NotasCore"),
        .testTarget(name: "NotasCoreTests", dependencies: ["NotasCore"])
    ]
)
