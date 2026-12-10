import AppKit

/// One window (or tab) per document: sidebar on the left, reading view / editor on the right.
final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSToolbarDelegate, NSMenuItemValidation {
    let splitVC = NSSplitViewController()
    let sidebar = SidebarController()
    let contentVC = ContentViewController()
    private var modeGroup: NSToolbarItemGroup?
    private var sidebarItem: NSSplitViewItem!
    private var sidebarObservation: NSKeyValueObservation?
    private static let modeItem = NSToolbarItem.Identifier("twofold.mode")

    init() {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 820),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 600, height: 400)
        window.tabbingMode = .preferred
        window.tabbingIdentifier = "twofold.document"
        window.toolbarStyle = .unified
        super.init(window: window)
        window.delegate = self
        shouldCascadeWindows = true

        contentVC.windowController = self
        contentVC.sidebar = sidebar
        sidebar.onSelectHeading = { [weak self] heading in self?.contentVC.go(to: heading) }
        sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebar)
        sidebarItem.minimumThickness = 200
        sidebarItem.maximumThickness = 460
        sidebarItem.preferredThicknessFraction = 0.21
        sidebarItem.canCollapse = true
        sidebarItem.isCollapsed = !Prefs.showSidebar
        splitVC.addSplitViewItem(sidebarItem)
        let contentItem = NSSplitViewItem(viewController: contentVC)
        contentItem.minimumThickness = 380
        splitVC.addSplitViewItem(contentItem)
        splitVC.splitView.autosaveName = "TwofoldSidebar"
        window.contentViewController = splitVC
        window.setContentSize(NSSize(width: 1180, height: 820))
        windowFrameAutosaveName = "TwofoldDocumentWindow"
        sidebarObservation = sidebarItem.observe(\.isCollapsed, options: [.new]) { item, _ in
            Prefs.showSidebar = !item.isCollapsed
        }

        let toolbar = NSToolbar(identifier: "TwofoldToolbar")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        toolbar.allowsUserCustomization = false
        window.toolbar = toolbar
    }

    required init?(coder: NSCoder) { fatalError("2fold builds its windows in code") }

    override var document: AnyObject? {
        didSet {
            guard let doc = document as? MarkdownDocument else { return }
            contentVC.document = doc
            sidebar.currentFile = doc.fileURL
            contentVC.start()
            refreshTitles()
            (NSApp.delegate as? AppDelegate)?.closeWelcome()
        }
    }

    override func synchronizeWindowTitleWithDocumentName() {
        super.synchronizeWindowTitleWithDocumentName()
        if let doc = document as? MarkdownDocument { sidebar.currentFile = doc.fileURL }
        refreshTitles()
    }

    private func refreshTitles() {
        guard let window, let doc = document as? MarkdownDocument else { return }
        window.subtitle = doc.fileURL.map { ($0.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath } ?? ""
        TabTitles.refreshAll()
    }

    func windowWillClose(_ notification: Notification) {
        contentVC.tearDown()
        DispatchQueue.main.async { TabTitles.refreshAll() }
    }

    // MARK: Toolbar

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.toggleSidebar, .sidebarTrackingSeparator, .flexibleSpace, Self.modeItem]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard id == Self.modeItem else { return nil }
        let images = [("book", "Read"), ("rectangle.split.2x1", "Side by Side"), ("pencil", "Edit")].map {
            NSImage(systemSymbolName: $0.0, accessibilityDescription: $0.1) ?? NSImage()
        }
        let group = NSToolbarItemGroup(itemIdentifier: id, images: images, selectionMode: .selectOne,
                                       labels: ["Read", "Side by Side", "Edit"], target: self, action: #selector(modeClicked(_:)))
        group.label = "View"
        let tips = ["Read (⌘1)", "Side by Side (⌘2)", "Edit (⌘3)"]
        for (i, item) in group.subitems.enumerated() { item.toolTip = tips[i] }
        group.selectedIndex = [ViewMode.read: 0, .split: 1, .edit: 2][contentVC.mode] ?? 0
        modeGroup = group
        return group
    }

    @objc private func modeClicked(_ sender: NSToolbarItemGroup) {
        contentVC.setMode([.read, .split, .edit][max(0, min(2, sender.selectedIndex))])
    }

    func modeDidChange(_ mode: ViewMode) {
        modeGroup?.selectedIndex = [ViewMode.read: 0, .split: 1, .edit: 2][mode] ?? 0
    }

    // MARK: Menu commands

    @objc func showReadMode(_ sender: Any?) { contentVC.setMode(.read) }
    @objc func showSplitMode(_ sender: Any?) { contentVC.setMode(.split) }
    @objc func showEditMode(_ sender: Any?) { contentVC.setMode(.edit) }
    @objc func toggleEditing(_ sender: Any?) { contentVC.setMode(contentVC.mode == .read ? .edit : .read) }
    @objc func toggleSideBySide(_ sender: Any?) { contentVC.setMode(contentVC.mode == .split ? .read : .split) }
    @objc func zoomIn(_ sender: Any?) { contentVC.zoom(1) }
    @objc func zoomOut(_ sender: Any?) { contentVC.zoom(-1) }
    @objc func zoomReset(_ sender: Any?) { contentVC.zoom(0) }
    @objc func exportPDF(_ sender: Any?) { contentVC.exportPDF() }
    @objc func showContentsList(_ sender: Any?) { showSidebar(); sidebar.showMode(.contents) }
    @objc func showFilesList(_ sender: Any?) { showSidebar(); sidebar.showMode(.files) }

    private func showSidebar() { if sidebarItem.isCollapsed { sidebarItem.animator().isCollapsed = false } }

    @objc func revealInFinder(_ sender: Any?) {
        guard let url = (document as? MarkdownDocument)?.fileURL else { return NSSound.beep() }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    @objc func copyFilePath(_ sender: Any?) {
        guard let url = (document as? MarkdownDocument)?.fileURL else { return NSSound.beep() }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    @objc func reloadFromDisk(_ sender: Any?) {
        guard let doc = document as? MarkdownDocument, doc.fileURL != nil else { return NSSound.beep() }
        if doc.isDocumentEdited {
            doc.resolveConflict(reload: true)
        } else {
            doc.fileModificationDate = nil
            doc.checkDisk()
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(showReadMode(_:)): item.state = contentVC.mode == .read ? .on : .off
        case #selector(showSplitMode(_:)): item.state = contentVC.mode == .split ? .on : .off
        case #selector(showEditMode(_:)): item.state = contentVC.mode == .edit ? .on : .off
        case #selector(showContentsList(_:)): item.state = sidebar.mode == .contents && !sidebarItem.isCollapsed ? .on : .off
        case #selector(showFilesList(_:)): item.state = sidebar.mode == .files && !sidebarItem.isCollapsed ? .on : .off
        case #selector(revealInFinder(_:)), #selector(copyFilePath(_:)), #selector(reloadFromDisk(_:)):
            return (document as? MarkdownDocument)?.fileURL != nil
        default: break
        }
        return true
    }
}

/// Tabs for files with the same name ("CLAUDE.md" from two projects) also show their folder.
enum TabTitles {
    static func refreshAll() {
        let docs = NSDocumentController.shared.documents.compactMap { $0 as? MarkdownDocument }
        var counts: [String: Int] = [:]
        for d in docs { counts[d.displayName ?? "", default: 0] += 1 }
        for d in docs {
            guard let window = d.windowController?.window else { continue }
            let name = d.displayName ?? ""
            if counts[name, default: 0] > 1, let folder = d.fileURL?.deletingLastPathComponent().lastPathComponent {
                window.tab.title = "\(name) — \(folder)"
            } else {
                window.tab.title = name
            }
            window.tab.toolTip = d.fileURL?.path
        }
    }
}
