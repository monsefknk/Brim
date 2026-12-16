// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BrimKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "BrimKit", targets: ["BrimKit"])],
    targets: [
        .target(name: "BrimKit"),
        .testTarget(name: "BrimKitTests", dependencies: ["BrimKit"]),
    ]
)
