// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "TVScope", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "TVScope"),
    .testTarget(name: "TVScopeTests", dependencies: ["TVScope"])
])
