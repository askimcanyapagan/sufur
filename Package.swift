// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Sufur",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "SufurCore"),
        .executableTarget(name: "Sufur", dependencies: ["SufurCore"]),
        .testTarget(name: "SufurCoreTests", dependencies: ["SufurCore"]),
    ]
)
