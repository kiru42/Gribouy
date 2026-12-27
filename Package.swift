// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "DrawPen",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "DrawPenCore"),
        .executableTarget(
            name: "DrawPen",
            dependencies: ["DrawPenCore"],
            exclude: ["Resources"],
            swiftSettings: [.defaultIsolation(MainActor.self)]
        ),
        .testTarget(name: "DrawPenCoreTests", dependencies: ["DrawPenCore"], resources: [.copy("Fixtures")]),
    ]
)
