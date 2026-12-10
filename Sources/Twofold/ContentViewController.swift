import AppKit
import TwofoldCore

/// Editor and reading view side by side. When only one of them shows, the divider takes
/// no room and isn't drawn at all.
final class PaneSplitView: NSSplitView {
    var showsDivider = true { didSet { needsLayout = true; needsDisplay = true } }
    override var dividerThickness: CGFloat { showsDivider ? super.dividerThickness : 0 }
    override func drawDivider(in rect: NSRect) { if showsDivider { super.drawDivider(in: rect) } }
}

/// The right-hand side of a window: the reading view, the editor, or both side by side,
/// with the find bar, notices and the status strip.
final class ContentViewController: NSViewController, PreviewDelegate, NSSplitViewDelegate {
    weak var document: MarkdownDocument?
    weak var windowController: DocumentWindowController?
    weak var sidebar: SidebarController?

    let preview = PreviewController()
    private(set) var editorIfLoaded: EditorController?
    private(set) var mode: ViewMode = .read
    private(set) var hasLoaded = false

    private let panes = PaneSplitView()
    /// Which side the reader last scrolled, clicked or typed in: that side leads, the other follows.
    private enum Pane { case none, editor, preview }
    private var leader: Pane = .none
    private let editorPane = NSView()
    private let previewPane = NSView()
    private let findBar = FindBar()
    private let status = StatusBar()
    private let banner = Banner()

    private var headings: [Heading] = []
    private var words = 0
    private var previewStale = false
    private var renderWork: DispatchWorkItem?
    private var analysisWork: DispatchWorkItem?
    private var previewLine: Double = 0
    private var editorLine: Double = 0
    private var splitRatio: CGFloat = 0.5
    private var observers: [NSObjectProtocol] = []

    deinit { observers.forEach(NotificationCenter.default.removeObserver) }

    // MARK: Building the view

    override func loadView() {
        let root = NSView()
        preview.delegate = self

        panes.isVertical = true
        panes.dividerStyle = .thin
        panes.delegate = self
        panes.addArrangedSubview(editorPane)
        panes.addArrangedSubview(previewPane)

        let previewStack = NSStackView(views: [findBar, preview.webView])
        previewStack.orientation = .vertical
        previewStack.spacing = 0
        pin(previewStack, in: previewPane)
        for v in [findBar, preview.webView] as [NSView] {
            v.widthAnchor.constraint(equalTo: previewStack.widthAnchor).isActive = true
        }
        preview.webView.setContentHuggingPriority(.defaultLow, for: .vertical)
        findBar.isHidden = true
        findBar.onSearch = { [weak self] q, cs in self?.runFind(q, cs) }
        findBar.onStep = { [weak self] d in self?.stepFind(d) }
        findBar.onClose = { [weak self] in self?.hideFindBar() }

        let main = NSStackView(views: [banner, panes, status])
        main.orientation = .vertical
        main.spacing = 0
        main.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(main)
        NSLayoutConstraint.activate([
            main.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor),
            main.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            main.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            main.bottomAnchor.constraint(equalTo: root.bottomAnchor)
        ])
        for v in [banner, panes, status] as [NSView] {
            v.widthAnchor.constraint(equalTo: main.widthAnchor).isActive = true
        }
        panes.setContentHuggingPriority(.defaultLow, for: .vertical)
        banner.isHidden = true
        view = root
    }

    private func pin(_ child: NSView, in parent: NSView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
        ])
    }

    // MARK: Starting up

    func start() {
        guard let document, !hasLoaded else { return }
        _ = view
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSTextStorage.didProcessEditingNotification, object: document.storage, queue: nil) { [weak self] note in
            guard let storage = note.object as? NSTextStorage, storage.editedMask.contains(.editedCharacters) else { return }
            self?.textDidChange()
        })
        observers.append(center.addObserver(forName: .twofoldTextReplaced, object: document, queue: .main) { [weak self] _ in
            self?.status.flash("Updated from disk")
            self?.banner.isHidden = true
        })
        observers.append(center.addObserver(forName: .twofoldFileConflict, object: document, queue: .main) { [weak self] _ in
            self?.showConflict()
        })
        observers.append(center.addObserver(forName: Prefs.changed, object: nil, queue: .main) { [weak self] _ in
            self?.applyPrefs()
        })

        let fragment = document.pendingFragment
        document.pendingFragment = nil
        let line = fragment == nil ? (ReadingPositions.line(for: document.fileURL) ?? 0) : 0
        previewLine = line
        editorLine = line
        preview.load(text: document.text, base: twofoldFileBase(for: document.fileURL), line: line, fragment: fragment)
        analyse(now: true)
        let empty = document.fileURL == nil && document.storage.length == 0
        setMode(empty ? .edit : .read)
        if empty == false, line > 0 { editorIfLoaded?.scroll(toLine: line) }
        hasLoaded = true
        updateStatus()
    }

    func tearDown() {
        if let url = document?.fileURL { ReadingPositions.save(mode == .edit ? editorLine : previewLine, for: url) }
        ReadingPositions.flush()
        editorIfLoaded?.tearDown()
        observers.forEach(NotificationCenter.default.removeObserver)
        observers.removeAll()
    }

    private func applyPrefs() {
        preview.setOptions(Prefs.webOptions)
        preview.applyZoom()
        editorIfLoaded?.applyPrefs()
        updateStatus()
    }

    // MARK: Modes

    private func ensureEditor() -> EditorController? {
        if let editorIfLoaded { return editorIfLoaded }
        guard let document else { return nil }
        let editor = EditorController(document: document)
        pin(editor.scrollView, in: editorPane)
        editor.onScroll = { [weak self] line in self?.editorScrolled(line) }
        editor.onUserAct = { [weak self] in self?.leader = .editor }
        observers.append(NotificationCenter.default.addObserver(forName: NSTextView.didChangeSelectionNotification,
                                                                object: editor.textView, queue: .main) { [weak self] _ in
            self?.updateStatus()
        })
        editorIfLoaded = editor
        return editor
    }

    func setMode(_ new: ViewMode, focus: Bool = true) {
        let old = mode
        let carry = old == .edit ? (editorIfLoaded?.topLine() ?? editorLine) : previewLine
        if old == .split, panes.bounds.width > 0, !editorPane.isHidden {
            splitRatio = max(0.2, min(0.8, editorPane.frame.width / panes.bounds.width))
        }
        mode = new
        leader = .none
        if new != .read { _ = ensureEditor() }
        editorPane.isHidden = new == .read
        previewPane.isHidden = new == .edit
        panes.showsDivider = new == .split
        panes.adjustSubviews()
        if new == .split { panes.setPosition(panes.bounds.width * splitRatio, ofDividerAt: 0) }
        if new != .edit && previewStale { refreshPreview() }
        if old != new {
            if old != .edit && new != .read { editorIfLoaded?.scroll(toLine: carry) }
            if old == .edit && new != .edit { preview.scrollTo(line: carry); previewLine = carry }
            if new == .edit { editorLine = carry }
        }
        if new != .read, findBar.isHidden == false { hideFindBar() }
        windowController?.modeDidChange(new)
        if focus {
            let target: NSView? = new == .read ? preview.webView : editorIfLoaded?.textView
            view.window?.makeFirstResponder(target)
        }
        updateActiveHeading()
        updateStatus()
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposed: CGFloat, ofSubviewAt i: Int) -> CGFloat { max(proposed, 220) }
    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposed: CGFloat, ofSubviewAt i: Int) -> CGFloat {
        min(proposed, splitView.bounds.width - 220)
    }

    // MARK: When the text changes

    private func textDidChange() {
        editorIfLoaded?.textChanged()
        if mode == .edit { previewStale = true } else { scheduleRender() }
        analyse(now: false)
    }

    private func scheduleRender() {
        renderWork?.cancel()
        // Wait a little longer for files that take longer to draw, so typing stays smooth.
        let delay = min(0.7, max(0.05, preview.lastRenderMS / 1000 * 1.5))
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview() }
        renderWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func refreshPreview() {
        guard let document else { return }
        previewStale = false
        preview.update(text: document.text)
    }

    /// Headings and word count, worked out away from the main thread.
    private func analyse(now: Bool) {
        analysisWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self, let document = self.document else { return }
            let snapshot = (document.storage.string as NSString).copy() as! NSString
            DispatchQueue.global(qos: .userInitiated).async {
                let headings = MarkdownOutline.headings(in: snapshot as String)
                let words = WordCount.count(snapshot)
                DispatchQueue.main.async { [weak self] in
                    guard let self else { return }
                    self.headings = headings
                    self.words = words
                    self.sidebar?.setHeadings(headings)
                    self.updateActiveHeading()
                    self.updateStatus()
                }
            }
        }
        analysisWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + (now ? 0 : 0.3), execute: work)
    }

    private func updateStatus() {
        guard isViewLoaded else { return }
        let minutes = max(1, Int((Double(words) / 220).rounded()))
        var info = "\(words.formatted()) words · \(minutes) min read"
        if mode != .read, let editor = editorIfLoaded { info += " · Line \(editor.currentLine() + 1)" }
        status.setInfo(info)
        status.setZoom(mode == .edit ? "\(Int(Prefs.editorFontSize)) pt" : "\(Int((Prefs.previewZoom * 100).rounded()))%")
    }

    func caretMoved() { updateStatus() }

    // MARK: Scrolling in step

    func previewUserActed() { leader = .preview }

    private func editorScrolled(_ line: Double) {
        editorLine = line
        if mode == .edit {
            updateActiveHeading()
            ReadingPositions.save(line, for: document?.fileURL)
        } else if mode == .split, leader == .editor {
            previewLine = line
            preview.scrollTo(line: line)
            updateActiveHeading()
        }
    }

    func previewDidScroll(toLine line: Double) {
        previewLine = line
        ReadingPositions.save(line, for: document?.fileURL)
        if mode == .split, leader == .preview { editorIfLoaded?.scroll(toLine: line) }
        updateActiveHeading()
    }

    private func updateActiveHeading() {
        let line = mode == .edit ? editorLine : previewLine
        var lo = 0, hi = headings.count - 1, found = -1
        while lo <= hi {
            let mid = (lo + hi) / 2
            if Double(headings[mid].line) <= line + 0.6 { found = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        sidebar?.setActive(found)
    }

    /// The sidebar asked for a heading.
    func go(to heading: Heading) {
        leader = .none  // both sides are moved here, neither follows the other
        if mode != .read { editorIfLoaded?.select(line: heading.line) }
        if mode != .edit {
            preview.scrollTo(line: Double(heading.line), smooth: true)
            previewLine = Double(heading.line)
        } else {
            editorLine = Double(heading.line)
        }
    }

    func jump(toFragment fragment: String) {
        if mode == .edit { setMode(.read) }
        preview.scrollTo(fragment: fragment)
    }

    // MARK: From the reading view

    func previewDidRender(milliseconds: Double) {}

    func previewOpenLink(_ href: String) { LinkOpener.open(href, from: document?.fileURL) }

    func previewHover(_ href: String) { status.setHover(href) }

    func previewToggleTask(line: Int) { document?.toggleTask(atLine: line) }

    func previewOpenDroppedFile(_ url: URL) {
        if LinkOpener.markdownExtensions.contains(url.pathExtension.lowercased()) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, _ in }
        } else {
            NSSound.beep()
        }
    }

    func previewEditHere(line: Int) {
        if mode == .read { setMode(.split) }
        editorIfLoaded?.select(line: line)
        view.window?.makeFirstResponder(editorIfLoaded?.textView)
    }

    // MARK: Find (reading view)

    func previewFind(_ sender: Any?) {
        let tag = (sender as? NSValidatedUserInterfaceItem)?.tag ?? NSTextFinder.Action.showFindInterface.rawValue
        switch NSTextFinder.Action(rawValue: tag) {
        case .nextMatch: findBar.isHidden ? showFindBar() : stepFind(1)
        case .previousMatch: findBar.isHidden ? showFindBar() : stepFind(-1)
        case .hideFindInterface: hideFindBar()
        case .setSearchString:
            preview.selectionText { [weak self] text in
                guard let self, !text.isEmpty else { return }
                self.findBar.field.stringValue = text
                self.showFindBar()
                self.runFind(text, self.findBar.caseSensitive)
            }
        default: showFindBar()
        }
    }

    func showFindBar() {
        if mode == .edit { setMode(.read, focus: false) }
        findBar.isHidden = false
        view.window?.makeFirstResponder(findBar.field)
        findBar.field.selectText(nil)
        if !findBar.field.stringValue.isEmpty { runFind(findBar.field.stringValue, findBar.caseSensitive) }
    }

    func hideFindBar() {
        findBar.isHidden = true
        preview.findClear()
        view.window?.makeFirstResponder(mode == .edit ? editorIfLoaded?.textView : preview.webView)
    }

    private func runFind(_ query: String, _ caseSensitive: Bool) {
        preview.find(query, caseSensitive: caseSensitive) { [weak self] count, index in self?.findBar.show(count: count, index: index) }
    }

    private func stepFind(_ direction: Int) {
        preview.findStep(direction) { [weak self] count, index in self?.findBar.show(count: count, index: index) }
    }

    // MARK: Zoom

    func zoom(_ step: Int) {
        let editorFocused = view.window?.firstResponder === editorIfLoaded?.textView
        if mode == .edit || (mode == .split && editorFocused) {
            Prefs.editorFontSize = step == 0 ? 13 : Prefs.editorFontSize + Double(step)
        } else {
            Prefs.previewZoom = step == 0 ? 1 : Prefs.previewZoom + Double(step) * 0.1
        }
    }

    // MARK: Conflicts

    private func showConflict() {
        banner.show("“\(document?.displayName ?? "This file")” was changed by another app while you had unsaved edits here.", [
            ("Use the Version on Disk", { [weak self] in self?.document?.resolveConflict(reload: true) }),
            ("Keep My Edits", { [weak self] in self?.document?.resolveConflict(reload: false) })
        ])
    }

    // MARK: Printing and PDF

    private func preparePrinting(_ then: @escaping (NSPrintInfo) -> Void) {
        if previewStale { refreshPreview() }
        if preview.webView.bounds.width < 10 { setMode(.read, focus: false) }
        preview.prepareForPrint {
            let info = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
            info.topMargin = 40
            info.bottomMargin = 40
            info.leftMargin = 40
            info.rightMargin = 40
            info.horizontalPagination = .automatic
            info.verticalPagination = .automatic
            info.isHorizontallyCentered = false
            info.isVerticallyCentered = false
            then(info)
        }
    }

    func printDocument() {
        guard let window = view.window else { return }
        preparePrinting { [weak self] info in
            guard let self else { return }
            let op = self.preview.printOperation(with: info)
            op.jobTitle = self.document?.displayName ?? "2fold"
            op.showsPrintPanel = true
            op.showsProgressPanel = true
            op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
        }
    }

    func exportPDF() {
        guard let window = view.window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.pdf]
        let base = (document?.displayName as NSString?)?.deletingPathExtension ?? "Document"
        panel.nameFieldStringValue = base + ".pdf"
        if let folder = document?.fileURL?.deletingLastPathComponent() { panel.directoryURL = folder }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let url = panel.url, let self else { return }
            self.preparePrinting { info in
                info.jobDisposition = .save
                info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL.rawValue] = url
                let op = self.preview.printOperation(with: info)
                op.showsPrintPanel = false
                op.showsProgressPanel = true
                op.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
                self.status.flash("Saved \(url.lastPathComponent)")
            }
        }
    }
}
