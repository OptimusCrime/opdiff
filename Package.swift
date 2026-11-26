// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "opdiff",
    platforms: [.macOS(.v14)],
    products: [
        // The binary keeps the command-line name; the .app bundle wraps it (scripts/build-app.sh).
        .executable(name: "opdiff", targets: ["OptimusDiff"])
    ],
    dependencies: [
        // Syntax highlighting: highlight.js in JavaScriptCore, ~190 languages, 250 themes.
        .package(url: "https://github.com/smittytone/HighlighterSwift", from: "3.1.0"),
        // Markdown parsing (cmark-gfm): tables, task lists, strikethrough. Used only in DiffCore.
        .package(url: "https://github.com/swiftlang/swift-markdown", from: "0.9.0"),
    ],
    targets: [
        // Git + diff parsing, no UI. Kept separate so it can be unit tested.
        .target(
            name: "DiffCore",
            dependencies: [.product(name: "Markdown", package: "swift-markdown")],
            path: "Sources/DiffCore"),
        // The SwiftUI app.
        .executableTarget(
            name: "OptimusDiff",
            dependencies: ["DiffCore", .product(name: "Highlighter", package: "HighlighterSwift")],
            path: "Sources/OptimusDiff"),
        .testTarget(name: "DiffCoreTests", dependencies: ["DiffCore"], path: "Tests/DiffCoreTests"),
    ]
)
