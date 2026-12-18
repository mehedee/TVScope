// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "TVMonitor", platforms: [.macOS(.v14)], targets: [
    .executableTarget(name: "TVMonitor"),
    .testTarget(name: "TVMonitorTests", dependencies: ["TVMonitor"])
])
