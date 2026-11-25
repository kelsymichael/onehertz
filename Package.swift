// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "onehertz",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "OneHertzCore", targets: ["OneHertzCore"]),
        .executable(name: "hz", targets: ["hz"]),
        .executable(name: "OneHertzApp", targets: ["OneHertzApp"]),
    ],
    targets: [
        .target(name: "OneHertzCore"),
        .executableTarget(name: "hz", dependencies: ["OneHertzCore"]),
        // The menu-bar app. script/build_app.sh wraps this binary in OneHertz.app and
        // compiles AppIcon.icon (an Icon Composer document) into it with actool.
        .executableTarget(name: "OneHertzApp", dependencies: ["OneHertzCore"], exclude: ["AppIcon.icon"]),
        .testTarget(name: "OneHertzCoreTests", dependencies: ["OneHertzCore"]),
    ]
)
