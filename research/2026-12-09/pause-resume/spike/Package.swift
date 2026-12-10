// swift-tools-version: 6.0
import PackageDescription
let package = Package(
    name: "pause-spike",
    platforms: [.macOS("27.0")],
    dependencies: [.package(name: "onehertz", path: "<local path to this repository>")],
    targets: [.executableTarget(name: "pause-spike", dependencies: [.product(name: "OneHertzCore", package: "onehertz")],
                                swiftSettings: [.swiftLanguageMode(.v5)])]
)
