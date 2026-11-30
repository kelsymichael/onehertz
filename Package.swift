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
    dependencies: [
        // In-app updates for public builds. Pinned exactly: a new Sparkle is a reviewed change.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        .target(name: "OneHertzCore"),
        .executableTarget(name: "hz", dependencies: ["OneHertzCore"]),
        // The menu-bar app. script/build_app.sh wraps this binary in OneHertz.app and
        // compiles AppIcon.icon (an Icon Composer document) into it with actool.
        .executableTarget(
            name: "OneHertzApp",
            dependencies: ["OneHertzCore", .product(name: "Sparkle", package: "Sparkle")],
            exclude: ["AppIcon.icon"],
            // script/build_app.sh puts Sparkle.framework in OneHertz.app/Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "OneHertzCoreTests", dependencies: ["OneHertzCore"]),
    ]
)
