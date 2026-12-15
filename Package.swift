// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "ChatGPTPill",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "ChatGPTPill", targets: ["ChatGPTPill"])
    ],
    targets: [
        .executableTarget(name: "ChatGPTPill")
    ]
)
