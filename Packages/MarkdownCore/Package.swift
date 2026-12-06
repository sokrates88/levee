// swift-tools-version:5.7
import PackageDescription

let package = Package(
    name: "MarkdownCore",
    platforms: [.macOS(.v12), .iOS(.v17)],
    products: [
        .library(name: "MarkdownCore", targets: ["MarkdownCore"]),
        .executable(name: "markdown-probe", targets: ["MarkdownProbe"])
    ],
    targets: [
        .target(name: "MarkdownCore", path: "Sources/MarkdownCore"),
        // XCTest needs a full Xcode install; this probe runs the same
        // invariants from a plain command line so CI and a bare machine agree.
        .executableTarget(name: "MarkdownProbe",
                          dependencies: ["MarkdownCore"],
                          path: "Sources/MarkdownProbe"),
        .testTarget(
            name: "MarkdownCoreTests",
            dependencies: ["MarkdownCore"],
            path: "Tests/MarkdownCoreTests"
        )
    ]
)
