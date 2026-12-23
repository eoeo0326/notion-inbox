// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "NotionInbox",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "NotionClient"),
        .executableTarget(name: "NotionInbox", dependencies: ["NotionClient"]),
        .testTarget(name: "NotionClientTests", dependencies: ["NotionClient"]),
    ]
)
