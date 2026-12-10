import AppKit
import TwofoldCore

private final class SidebarCell: NSTableCellView {
    let label = NSTextField(labelWithString: "")
    let icon = NSImageView()
    private var leading: NSLayoutConstraint!
    private var iconWidth: NSLayoutConstraint!

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        label.lineBreakMode = .byTruncatingTail
        label.alignment = .natural
        label.baseWritingDirection = .natural
        label.translatesAutoresizingMaskIntoConstraints = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        icon.imageScaling = .scaleProportionallyDown
        addSubview(icon)
        addSubview(label)
        textField = label
        imageView = icon
        leading = icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 4)
        iconWidth = icon.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            leading, iconWidth,
            icon.heightAnchor.constraint(equalToConstant: 16),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            label.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 4),
            label.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -4),
            label.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ text: String, indent: CGFloat, font: NSFont, color: NSColor, image: NSImage?) {
        label.stringValue = text
        label.font = font
        label.textColor = color
        label.toolTip = text
        icon.image = image
        iconWidth.constant = image == nil ? 0 : 16
        leading.constant = 4 + indent
    }
}

/// The sidebar: the file's headings (with a filter box), or the other Markdown files in
/// the same folder.
final class SidebarController: NSViewController, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    enum Mode: String { case contents, files }

    var onSelectHeading: ((Heading) -> Void)?
    private(set) var mode = Mode(rawValue: Prefs.sidebarMode) ?? .contents
    private var headings: [Heading] = []
    private var shown: [Int] = []
    private var files: [URL] = []
    private var shownFiles: [URL] = []
    private var minLevel = 1
    private var active = -1
    private var quiet = false

    var currentFile: URL? { didSet { if oldValue != currentFile { loadFiles() } } }

    private let modeControl = NSSegmentedControl(labels: ["Contents", "Files"], trackingMode: .selectOne, target: nil, action: nil)
    private let filter = NSSearchField()
    private let table = NSTableView()
    private let scroll = NSScrollView()
    private let empty = NSTextField(labelWithString: "")

    override func loadView() {
        let root = NSView()
        modeControl.target = self
        modeControl.action = #selector(modeChanged)
        modeControl.selectedSegment = mode == .contents ? 0 : 1
        modeControl.segmentDistribution = .fillEqually
        modeControl.controlSize = .small
        filter.placeholderString = "Filter"
        filter.controlSize = .small
        filter.delegate = self
        filter.sendsSearchStringImmediately = true

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.headerView = nil
        table.style = .sourceList
        table.rowHeight = 24
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(rowClicked)
        table.allowsEmptySelection = true
        table.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false

        empty.textColor = .tertiaryLabelColor
        empty.alignment = .center
        empty.font = .systemFont(ofSize: 12)

        for v in [modeControl, filter, scroll, empty] as [NSView] {
            v.translatesAutoresizingMaskIntoConstraints = false
            root.addSubview(v)
        }
        NSLayoutConstraint.activate([
            modeControl.topAnchor.constraint(equalTo: root.safeAreaLayoutGuide.topAnchor, constant: 8),
            modeControl.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            modeControl.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            filter.topAnchor.constraint(equalTo: modeControl.bottomAnchor, constant: 8),
            filter.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 12),
            filter.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -12),
            scroll.topAnchor.constraint(equalTo: filter.bottomAnchor, constant: 6),
            scroll.leadingAnchor.constraint(equalTo: root.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: root.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: root.bottomAnchor),
            empty.centerXAnchor.constraint(equalTo: root.centerXAnchor),
            empty.topAnchor.constraint(equalTo: filter.bottomAnchor, constant: 40),
            empty.leadingAnchor.constraint(greaterThanOrEqualTo: root.leadingAnchor, constant: 12)
        ])
        view = root
        reload()
    }

    // MARK: Contents

    func setHeadings(_ new: [Heading]) {
        guard new != headings else { return }
        headings = new
        minLevel = headings.map(\.level).min() ?? 1
        if mode == .contents { reload() }
    }

    /// Highlight the heading the reader is in, without jumping anywhere.
    func setActive(_ index: Int) {
        guard index != active else { return }
        active = index
        guard mode == .contents, isViewLoaded else { return }
        quiet = true
        if let row = shown.firstIndex(of: index) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
            if view.window?.firstResponder !== table { table.scrollRowToVisible(row) }
        } else {
            table.deselectAll(nil)
        }
        quiet = false
    }

    // MARK: Files

    private func loadFiles() {
        guard let folder = currentFile?.deletingLastPathComponent() else { files = []; return }
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                   options: [.skipsHiddenFiles])) ?? []
        files = items.filter { LinkOpener.markdownExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        if mode == .files, isViewLoaded { reload() }
    }

    func showMode(_ new: Mode) {
        mode = new
        Prefs.sidebarMode = new.rawValue
        modeControl.selectedSegment = new == .contents ? 0 : 1
        if new == .files { loadFiles() }
        reload()
    }

    @objc private func modeChanged() { showMode(modeControl.selectedSegment == 0 ? .contents : .files) }

    // MARK: Table

    private func reload() {
        guard isViewLoaded else { return }
        let query = filter.stringValue.trimmingCharacters(in: .whitespaces)
        let match: (String) -> Bool = { query.isEmpty || $0.range(of: query, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
        if mode == .contents {
            shown = headings.indices.filter { match(headings[$0].text) }
            empty.stringValue = headings.isEmpty ? "No headings in this file" : (shown.isEmpty ? "Nothing matches" : "")
        } else {
            shownFiles = files.filter { match($0.lastPathComponent) }
            empty.stringValue = files.isEmpty ? "No other Markdown files here" : (shownFiles.isEmpty ? "Nothing matches" : "")
        }
        empty.isHidden = empty.stringValue.isEmpty
        quiet = true
        table.reloadData()
        if mode == .contents, let row = shown.firstIndex(of: active) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        } else if mode == .files, let current = currentFile, let row = shownFiles.firstIndex(of: current) {
            table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        quiet = false
    }

    func numberOfRows(in tableView: NSTableView) -> Int { mode == .contents ? shown.count : shownFiles.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let id = NSUserInterfaceItemIdentifier("cell")
        let cell = (tableView.makeView(withIdentifier: id, owner: self) as? SidebarCell) ?? SidebarCell(identifier: id)
        if mode == .contents {
            let h = headings[shown[row]]
            let depth = max(0, h.level - minLevel)
            let font: NSFont = depth == 0 ? .systemFont(ofSize: 13, weight: .semibold) : .systemFont(ofSize: depth == 1 ? 13 : 12)
            let color: NSColor = depth >= 2 ? .secondaryLabelColor : .labelColor
            cell.show(h.text.isEmpty ? "Untitled" : h.text, indent: CGFloat(min(depth, 5)) * 12, font: font, color: color, image: nil)
        } else {
            let url = shownFiles[row]
            let isCurrent = url == currentFile
            cell.show(url.lastPathComponent, indent: 0, font: .systemFont(ofSize: 13, weight: isCurrent ? .semibold : .regular),
                      color: .labelColor, image: NSWorkspace.shared.icon(forFile: url.path))
        }
        return cell
    }

    func tableViewSelectionDidChange(_ notification: Notification) {
        guard !quiet, table.selectedRow >= 0 else { return }
        choose(row: table.selectedRow)
    }

    @objc private func rowClicked() {
        guard table.clickedRow >= 0 else { return }
        choose(row: table.clickedRow)
    }

    private func choose(row: Int) {
        if mode == .contents {
            guard row < shown.count else { return }
            active = shown[row]
            onSelectHeading?(headings[shown[row]])
        } else {
            guard row < shownFiles.count, shownFiles[row] != currentFile else { return }
            LinkOpener.openLocal(shownFiles[row], fragment: nil)
        }
    }

    func controlTextDidChange(_ obj: Notification) { reload() }
}
