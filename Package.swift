// swift-tools-version: 6.0
// The swift-tools-version declares the minimum version of Swift required to build this package.

import CompilerPluginSupport
import PackageDescription

var targets: [Target] = [
    // Targets are the basic building blocks of a package, defining a module or a test suite.
    // Targets can depend on other targets in this package and products from dependencies.
    .target(
        name: "ReduxKit"
    ),
    .macro(
        name: "ReduxKitCompilerPlugin",
        dependencies: [
            .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
            .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            .product(name: "SwiftSyntaxBuilder", package: "swift-syntax")
        ]
    ),
    .target(
        name: "ReduxKitMacros",
        dependencies: ["ReduxKit", "ReduxKitCompilerPlugin"]
    ),
    .testTarget(
        name: "ReduxKitMacrosTests",
        dependencies: ["ReduxKit", "ReduxKitMacros"]
    ),
    .testTarget(
        name: "ReduxKitTests",
        dependencies: ["ReduxKit"]
    ),
    .target(
        name: "ReduxKitUI",
        dependencies: [
            .target(name: "ReduxKit")
        ]
    ),
    .target(
        name: "ReduxKitExtensions",
        dependencies: [
            .target(name: "ReduxKit"),
            .product(name: "Collections", package: "swift-collections")
        ]
    ),
    .testTarget(
        name: "ReduxKitExtensionsTests",
        dependencies: ["ReduxKitExtensions"]
    ),
    .target(
        name: "ReduxKitTesting",
        dependencies: [
            .target(name: "ReduxKit")
        ]
    ),
    .testTarget(
        name: "ReduxKitTestingTests",
        dependencies: ["ReduxKitTesting"]
    )
]

#if os(macOS)
targets += [
    .executableTarget(
        name: "ExampleApp",
        dependencies: [
            .target(name: "ReduxKit")
        ]
    )
]
#endif

let package = Package(
    name: "redux-kit",
    platforms: [.macOS(.v14), .iOS(.v17)],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other
        // packages.
        .library(
            name: "ReduxKit",
            targets: ["ReduxKit"]
        ),
        .library(
            name: "ReduxKitMacros",
            targets: ["ReduxKitMacros"]
        ),
        .library(
            name: "ReduxKitExtensions",
            targets: ["ReduxKitExtensions"]
        ),
        .library(
            name: "ReduxKitUI",
            targets: ["ReduxKitUI"]
        ),
        .library(
            name: "ReduxKitTesting",
            targets: ["ReduxKitTesting"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections", from: "1.1.4"),
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "600.0.1"..<"605.0.0")
    ],
    targets: targets
)
