import AppKit
import SwiftUI
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuItemValidation {
    private var welcome: NSWindowController?
    private var settings: NSWindowController?
    private var about: NSWindowController?
    /// New versions: the update window, 2fold ▸ Check for Updates…, Settings' section.
    private(set) var updater: Updater!
    private var updateWindow: UpdateWindowController?
    private var lastSnapshot: [String] = []

    func applicationWillFinishLaunching(_ notification: Notification) {
        Prefs.registerDefaults()
        // Edits reach the file about two seconds after typing stops, so other apps (and
        // Claude) reading the same file see them without waiting for 2fold to close.
        NSDocumentController.shared.autosavingDelay = 2
        NSApp.mainMenu = MainMenu.build()
        Prefs.applyAppearance()
        lastSnapshot = Prefs.snapshot
        let updater = Updater()
        let updateWindow = UpdateWindowController(updater: updater)
        updater.onShowWindow = { [weak updateWindow] activate in updateWindow?.show(activate: activate) }
        self.updater = updater
        self.updateWindow = updateWindow
        // Any change to 2fold's settings (menus or the Settings window) reaches every window.
        NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.updater?.settingsChanged() }   // checks switched on or off
            let now = Prefs.snapshot
            if now != self.lastSnapshot {
                self.lastSnapshot = now
                Prefs.announce()
            }
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        updater.start()
    }

    /// A file opened: the welcome window has done its job.
    func closeWelcome() { welcome?.close() }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool {
        // Update tests (--test-update-feed) expect the update window alone.
        if updater?.testing != true { showWelcome(nil) }
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
    func applicationWillTerminate(_ notification: Notification) { ReadingPositions.flush() }

    // MARK: Windows of its own

    @objc func showWelcome(_ sender: Any?) {
        if welcome == nil {
            let view = WelcomeView(
                recent: NSDocumentController.shared.recentDocumentURLs,
                open: { NSDocumentController.shared.openDocument(nil) },
                new: { NSDocumentController.shared.newDocument(nil) },
                tour: { [weak self] in self?.openFeatureTour(nil) },
                openURL: { url in NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in } })
            let window = NSWindow(contentViewController: NSHostingController(rootView: view))
            window.title = "Welcome to 2fold"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.center()
            welcome = NSWindowController(window: window)
        }
        welcome?.showWindow(nil)
    }

    @objc func showSettings(_ sender: Any?) {
        if settings == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: SettingsView(updater: updater) { [weak self] in
                self?.updateWindow?.show(activate: true)
            }))
            window.title = "2fold Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false   // kept for the next time it's opened
            window.center()
            settings = NSWindowController(window: window)
        }
        settings?.showWindow(nil)
    }

    /// 2fold's own About window, so the name logo shows (the standard panel only does text).
    @objc func showAbout(_ sender: Any?) {
        if about == nil {
            let window = NSWindow(contentViewController: NSHostingController(rootView: AboutView()))
            window.title = "About 2fold"
            window.styleMask = [.titled, .closable, .fullSizeContentView]
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.isReleasedWhenClosed = false
            window.standardWindowButton(.miniaturizeButton)?.isHidden = true
            window.standardWindowButton(.zoomButton)?.isHidden = true
            window.center()
            about = NSWindowController(window: window)
        }
        about?.showWindow(nil)
    }

    /// 2fold ▸ Check for Updates… (it reads "Update to 2fold <version>…" once one waits).
    @MainActor @objc func checkForUpdates(_ sender: Any?) {
        updateWindow?.show(activate: true)
        if updater.release == nil, updater.installState == .idle { updater.checkNow() }
    }

    @objc func openFeatureTour(_ sender: Any?) { openBundledCopy("Feature Tour", as: "Feature Tour.md") }
    @objc func showLicenses(_ sender: Any?) { openBundledCopy("THIRD-PARTY-NOTICES", as: "Open-Source Licences.md") }

    /// Files inside the app can't be changed (that would break its signature), so the
    /// tour and licences open as a copy in ~/Library/Application Support/2fold.
    private func openBundledCopy(_ name: String, as copyName: String) {
        guard let source = Bundle.main.url(forResource: name, withExtension: "md") else { return NSSound.beep() }
        let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("2fold", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let copy = folder.appendingPathComponent(copyName)
        if !NSDocumentController.shared.documents.contains(where: { $0.fileURL == copy }) {
            try? FileManager.default.removeItem(at: copy)
            try? FileManager.default.copyItem(at: source, to: copy)
        }
        NSDocumentController.shared.openDocument(withContentsOf: copy, display: true) { _, _, _ in }
    }

    @objc func makeDefaultApp(_ sender: Any?) {
        let alert = NSAlert()
        alert.messageText = "Open Markdown files with 2fold?"
        alert.informativeText = "Double-clicking a .md file in Finder will open it in 2fold. You can change this back any time: in Finder, choose Get Info on a .md file and change “Open with”."
        alert.addButton(withTitle: "Use 2fold")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, let markdown = UTType("net.daringfireball.markdown") else { return }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: markdown) { error in
            DispatchQueue.main.async { if let error { NSAlert(error: error).runModal() } }
        }
    }

    // MARK: Settings from the View menu

    @objc func chooseAppearance(_ sender: NSMenuItem) { Prefs.appearance = ["system", "light", "dark"][sender.tag] }
    @objc func chooseReadingFont(_ sender: NSMenuItem) { Prefs.readingFont = sender.tag == 0 ? "sans" : "serif" }
    @objc func choosePageWidth(_ sender: NSMenuItem) { Prefs.pageWidth = ["readable", "wide", "full"][sender.tag] }
    @objc func chooseInlineMath(_ sender: NSMenuItem) { Prefs.inlineMath = ["auto", "on", "off"][sender.tag] }
    @objc func toggleLineBreaks(_ sender: Any?) { Prefs.keepLineBreaks.toggle() }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(checkForUpdates(_:)):
            item.title = updater?.release.map { "Update to 2fold \($0.version)…" } ?? "Check for Updates…"
        case #selector(chooseAppearance(_:)): item.state = Prefs.appearance == ["system", "light", "dark"][item.tag] ? .on : .off
        case #selector(chooseReadingFont(_:)): item.state = Prefs.readingFont == (item.tag == 0 ? "sans" : "serif") ? .on : .off
        case #selector(choosePageWidth(_:)): item.state = Prefs.pageWidth == ["readable", "wide", "full"][item.tag] ? .on : .off
        case #selector(chooseInlineMath(_:)): item.state = Prefs.inlineMath == ["auto", "on", "off"][item.tag] ? .on : .off
        case #selector(toggleLineBreaks(_:)): item.state = Prefs.keepLineBreaks ? .on : .off
        default: break
        }
        return true
    }
}
