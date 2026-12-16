// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GYANLive",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "GYANLive",
            path: "GYANLive",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
        .testTarget(
            name: "GYANLiveTests",
            dependencies: ["GYANLive"],
            path: "GYANLiveTests",
            swiftSettings: [
                .defaultIsolation(MainActor.self),
            ]
        ),
    ]
)
