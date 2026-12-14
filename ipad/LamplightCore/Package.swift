// swift-tools-version:5.9
import PackageDescription

// The logic of the iPad app. No SwiftUI and no UIKit, so it is unit tested and mutation tested.
let package = Package(
    name: "LamplightCore",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "LamplightCore", targets: ["LamplightCore"]),
    ],
    targets: [
        .target(name: "LamplightCore"),
        .testTarget(name: "LamplightCoreTests", dependencies: ["LamplightCore"]),
    ]
)
