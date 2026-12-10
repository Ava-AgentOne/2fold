// swift-tools-version:6.0
// 2fold: a Markdown reader and editor for the Mac (named Twofold inside the code).
// Build with ./build.sh (Swift Package Manager only, no Xcode needed).
import PackageDescription

let package = Package(
    name: "Twofold",
    platforms: [.macOS(.v14)],
    targets: [
        // Shared by the app and the Finder preview: reading text files, finding headings.
        .target(name: "TwofoldCore", path: "Sources/TwofoldCore"),
        .executableTarget(
            name: "Twofold",
            dependencies: ["TwofoldCore"],
            path: "Sources/Twofold",
            linkerSettings: [.linkedFramework("WebKit"), .linkedFramework("JavaScriptCore")]
        ),
        // The Finder Space-bar preview. It is an app extension, so it starts in
        // NSExtensionMain instead of a main function of its own.
        .executableTarget(
            name: "TwofoldQuickLook",
            dependencies: ["TwofoldCore"],
            path: "Sources/TwofoldQuickLook",
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain"]),
                .linkedFramework("QuickLookUI"),
                .linkedFramework("JavaScriptCore")
            ]
        )
    ],
    swiftLanguageModes: [.v5]
)
