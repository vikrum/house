// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "House",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.6.0")
    ],
    targets: [
        .executableTarget(name: "House", dependencies: [
            .product(name: "Markdown", package: "swift-markdown")
        ]),
        .testTarget(name: "HouseTests", dependencies: ["House"])
    ],
    swiftLanguageModes: [.v5]
)
