// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Gribouy",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "GribouyCore"),
        .executableTarget(
            name: "Gribouy",
            dependencies: ["GribouyCore"],
            exclude: ["Resources"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "GribouyCoreTests", dependencies: ["GribouyCore"], resources: [.copy("Fixtures")]),
    ]
)
