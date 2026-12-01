// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "Eave",
    platforms: [.macOS("14.2")],
    targets: [
        .executableTarget(
            name: "Eave",
            path: "Sources/Eave"
        ),
        .testTarget(
            name: "EaveTests",
            dependencies: ["Eave"],
            path: "Tests/EaveTests"
        )
    ]
)
