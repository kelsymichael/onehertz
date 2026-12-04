// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "onehertz",
    platforms: [.macOS("27.0")],
    products: [
        .library(name: "OneHertzCore", targets: ["OneHertzCore"]),
        .executable(name: "hz", targets: ["hz"]),
        .executable(name: "OneHertzApp", targets: ["OneHertzApp"]),
        .executable(name: "OneHertzSnapshots", targets: ["OneHertzSnapshots"]),
    ],
    dependencies: [
        // In-app updates for public builds. Pinned exactly: a new Sparkle is a reviewed change.
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.10.1"),
    ],
    targets: [
        // One Objective-C function: Swift cannot catch an Objective-C exception.
        .target(name: "OneHertzGuard"),
        .target(name: "OneHertzCore", dependencies: ["OneHertzGuard"]),
        .executableTarget(name: "hz", dependencies: ["OneHertzCore"]),
        // The views and the model. A library, so the menu-bar app and the snapshot tool can
        // both use them (an executable target cannot be imported).
        .target(
            name: "OneHertzUI",
            dependencies: ["OneHertzCore", .product(name: "Sparkle", package: "Sparkle")]
        ),
        // The menu-bar app. script/build_app.sh wraps this binary in OneHertz.app and
        // compiles AppIcon.icon (an Icon Composer document) into it with actool.
        .executableTarget(
            name: "OneHertzApp",
            dependencies: ["OneHertzUI"],
            exclude: ["AppIcon.icon"],
            // script/build_app.sh puts Sparkle.framework in OneHertz.app/Contents/Frameworks.
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        // A developer tool: draws the views offscreen into image files and a text dump.
        .executableTarget(name: "OneHertzSnapshots", dependencies: ["OneHertzUI", "OneHertzCore"]),
        .testTarget(name: "OneHertzCoreTests", dependencies: ["OneHertzCore"]),
        .testTarget(name: "OneHertzUITests", dependencies: ["OneHertzUI", "OneHertzCore"]),
    ]
)
