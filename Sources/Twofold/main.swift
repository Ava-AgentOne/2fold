import AppKit

// `2fold --selftest` checks the editor and renderer without opening a window.
if CommandLine.arguments.contains("--selftest") { exit(SelfTest.run()) }

// `2fold --render-wordmarks <folder>` draws the name logo's styles to pictures.
if let i = CommandLine.arguments.firstIndex(of: "--render-wordmarks") {
    _ = NSApplication.shared
    let folder = CommandLine.arguments.count > i + 1 ? CommandLine.arguments[i + 1] : "."
    MainActor.assumeIsolated { WordmarkRenderer.run(into: folder) }  // top-level code runs on the main thread
    exit(0)
}

// 2fold has no storyboard or nib: the app delegate builds the menus in code.
let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.run()
