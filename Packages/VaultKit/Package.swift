// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "VaultKit",
    platforms: [.macOS(.v12), .iOS(.v17)],
    products: [
        .library(name: "VaultKit", targets: ["VaultKit"]),
        .executable(name: "vault-probe", targets: ["VaultProbe"])
    ],
    targets: [
        .target(name: "VaultKit", path: "Sources/VaultKit"),
        // XCTest needs a full Xcode install; the probe is the same set of
        // invariants runnable from a bare command line.
        .executableTarget(name: "VaultProbe",
                          dependencies: ["VaultKit"],
                          path: "Sources/VaultProbe"),
        .testTarget(
            name: "VaultKitTests",
            dependencies: ["VaultKit"],
            path: "Tests/VaultKitTests",
            exclude: ["Fixtures"]
        )
    ]
)
