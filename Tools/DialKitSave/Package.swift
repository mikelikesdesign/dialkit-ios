// swift-tools-version: 5.10
import PackageDescription

// The Save changes helper. It lives in its own package so apps that use DialKit
// never download or compile SwiftSyntax.
let package = Package(
    name: "DialKitSave",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "dialkit-save", targets: ["dialkit-save"])
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "600.0.0"..<"700.0.0")
    ],
    targets: [
        .target(
            name: "DialKitSaveCore",
            dependencies: [
                .product(name: "SwiftSyntax", package: "swift-syntax"),
                .product(name: "SwiftParser", package: "swift-syntax")
            ]
        ),
        .executableTarget(
            name: "dialkit-save",
            dependencies: ["DialKitSaveCore"]
        ),
        .testTarget(
            name: "DialKitSaveCoreTests",
            dependencies: ["DialKitSaveCore"]
        )
    ]
)
