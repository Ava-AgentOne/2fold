import AppKit
import TwofoldCore

/// The Markdown editor: plain text with colours, plus the small helpers that make writing
/// Markdown pleasant (lists that continue themselves, ⌘B for bold, dropping in pictures).
final class EditorTextView: NSTextView {
    weak var editor: EditorController?
    private let maxTextWidth: CGFloat = 860

    // Scrolling, clicking or typing here makes the editor the side that leads when both show.
    override func scrollWheel(with event: NSEvent) { editor?.onUserAct?(); super.scrollWheel(with: event) }
    override func mouseDown(with event: NSEvent) { editor?.onUserAct?(); super.mouseDown(with: event) }
    override func keyDown(with event: NSEvent) { editor?.onUserAct?(); super.keyDown(with: event) }

    // MARK: Layout: comfortable line length, centred in wide windows

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        let side = max(26, (newSize.width - maxTextWidth) / 2)
        if abs(textContainerInset.width - side) > 0.5 { textContainerInset = NSSize(width: side, height: 22) }
    }

    // MARK: Lists and quotes continue on Return

    private static let listPrefix = try! NSRegularExpression(
        pattern: #"^([ \t]*)(?:([-*+])|(\d{1,9})([.)]))([ \t]+)(\[[ xX]\][ \t]+)?"#)
    private static let quotePrefix = try! NSRegularExpression(pattern: #"^([ \t]*(?:>[ \t]?)+)"#)

    private func currentLine() -> (range: NSRange, text: String) {
        let s = string as NSString
        let range = s.lineRange(for: NSRange(location: selectedRange().location, length: 0))
        var text = s.substring(with: range)
        if text.hasSuffix("\n") { text.removeLast() }
        return (range, text)
    }

    override func insertNewline(_ sender: Any?) {
        let selection = selectedRange()
        guard selection.length == 0 else { return super.insertNewline(sender) }
        let (lineRange, line) = currentLine()
        let ns = line as NSString
        let whole = NSRange(location: 0, length: ns.length)
        let caretInLine = selection.location - lineRange.location

        if let m = Self.listPrefix.firstMatch(in: line, range: whole), caretInLine >= m.range.length {
            let rest = ns.substring(from: m.range.length).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                // Return on an empty item ends the list.
                replace(NSRange(location: lineRange.location, length: m.range.length), with: "")
                return
            }
            var next = ns.substring(with: m.range(at: 1))
            if m.range(at: 2).location != NSNotFound {
                next += ns.substring(with: m.range(at: 2))
            } else {
                next += String((Int(ns.substring(with: m.range(at: 3))) ?? 0) + 1) + ns.substring(with: m.range(at: 4))
            }
            next += ns.substring(with: m.range(at: 5))
            if m.range(at: 6).location != NSNotFound { next += "[ ] " }
            insertText("\n" + next, replacementRange: selection)
            return
        }
        if let m = Self.quotePrefix.firstMatch(in: line, range: whole), caretInLine >= m.range.length {
            let rest = ns.substring(from: m.range.length).trimmingCharacters(in: .whitespaces)
            if rest.isEmpty {
                replace(NSRange(location: lineRange.location, length: m.range.length), with: "")
                return
            }
            insertText("\n" + ns.substring(with: m.range(at: 1)), replacementRange: selection)
            return
        }
        super.insertNewline(sender)
    }

    // MARK: Tab / Shift-Tab move list items in and out

    private func selectedLines() -> [NSRange] {
        let s = string as NSString
        let whole = s.lineRange(for: selectedRange())
        var lines: [NSRange] = []
        var location = whole.location
        while location < NSMaxRange(whole) {
            let r = s.lineRange(for: NSRange(location: location, length: 0))
            lines.append(r)
            location = NSMaxRange(r)
            if r.length == 0 { break }
        }
        return lines.isEmpty ? [whole] : lines
    }

    private func isListLine(_ r: NSRange) -> NSTextCheckingResult? {
        let text = (string as NSString).substring(with: r)
        return Self.listPrefix.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length))
    }

    override func insertTab(_ sender: Any?) {
        let lines = selectedLines()
        guard lines.contains(where: { isListLine($0) != nil }) else { return super.insertTab(sender) }
        indent(lines, by: 1)
    }

    override func insertBacktab(_ sender: Any?) {
        indent(selectedLines(), by: -1)
    }

    @objc func twofoldIndent(_ sender: Any?) { indent(selectedLines(), by: 1) }
    @objc func twofoldOutdent(_ sender: Any?) { indent(selectedLines(), by: -1) }

    private func indent(_ lines: [NSRange], by direction: Int) {
        let s = string as NSString
        let selection = selectedRange()
        var edits: [(NSRange, String)] = []
        for r in lines {
            let text = s.substring(with: r)
            let unit: Int
            if let m = isListLine(r) { unit = m.range(at: 2).location != NSNotFound ? 2 : max(3, m.range(at: 3).length + 2) }
            else { unit = 4 }
            if direction > 0 {
                edits.append((NSRange(location: r.location, length: 0), String(repeating: " ", count: unit)))
            } else {
                let leading = text.prefix(while: { $0 == " " }).count
                let tab = text.hasPrefix("\t") ? 1 : 0
                let remove = tab == 1 ? 1 : min(unit, leading)
                if remove > 0 { edits.append((NSRange(location: r.location, length: remove), "")) }
            }
        }
        guard !edits.isEmpty else { return }
        let ranges = edits.map { NSValue(range: $0.0) }
        let strings = edits.map { $0.1 }
        guard shouldChangeText(inRanges: ranges, replacementStrings: strings) else { return }
        textStorage?.beginEditing()
        for (range, text) in edits.reversed() { textStorage?.replaceCharacters(in: range, with: text) }
        textStorage?.endEditing()
        didChangeText()
        let total = edits.reduce(0) { $0 + ($1.1 as NSString).length - $1.0.length }
        let first = edits.first.map { ($0.1 as NSString).length - $0.0.length } ?? 0
        setSelectedRange(NSRange(location: max(lines[0].location, selection.location + first),
                                 length: max(0, selection.length + total - first)))
    }

    // MARK: Format menu

    func replace(_ range: NSRange, with text: String, select: NSRange? = nil) {
        guard shouldChangeText(in: range, replacementString: text) else { return }
        textStorage?.replaceCharacters(in: range, with: text)
        didChangeText()
        setSelectedRange(select ?? NSRange(location: range.location + (text as NSString).length, length: 0))
    }

    private func wrap(_ marker: String) {
        let s = string as NSString
        let sel = selectedRange()
        let m = (marker as NSString).length
        // Already wrapped? Unwrap.
        if sel.location >= m, NSMaxRange(sel) + m <= s.length,
           s.substring(with: NSRange(location: sel.location - m, length: m)) == marker,
           s.substring(with: NSRange(location: NSMaxRange(sel), length: m)) == marker {
            let outer = NSRange(location: sel.location - m, length: sel.length + 2 * m)
            replace(outer, with: s.substring(with: sel), select: NSRange(location: sel.location - m, length: sel.length))
            return
        }
        let inner = s.substring(with: sel)
        replace(sel, with: marker + inner + marker, select: NSRange(location: sel.location + m, length: sel.length))
    }

    @objc func twofoldBold(_ sender: Any?) { wrap("**") }
    @objc func twofoldItalic(_ sender: Any?) { wrap("*") }
    @objc func twofoldStrike(_ sender: Any?) { wrap("~~") }
    @objc func twofoldCode(_ sender: Any?) { wrap("`") }
    @objc func twofoldHighlight(_ sender: Any?) { wrap("==") }

    @objc func twofoldLink(_ sender: Any?) {
        let sel = selectedRange()
        let text = (string as NSString).substring(with: sel)
        if text.hasPrefix("http://") || text.hasPrefix("https://") {
            replace(sel, with: "[](\(text))", select: NSRange(location: sel.location + 1, length: 0))
        } else {
            let inserted = "[\(text)](https://)"
            let urlStart = sel.location + (text as NSString).length + 3
            replace(sel, with: inserted, select: NSRange(location: urlStart, length: 8))
        }
    }

    /// Put a prefix on every selected line ("# ", "> ", "- " ...), or take it off again.
    private func setLinePrefix(_ make: (Int) -> String, strip: NSRegularExpression) {
        let s = string as NSString
        let lines = selectedLines()
        let texts = lines.map { s.substring(with: $0) }
        let allHave = texts.allSatisfy { t in
            strip.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)).map { $0.range.length > 0 } ?? false
        }
        var result = ""
        for (i, t) in texts.enumerated() {
            let ns = t as NSString
            let m = strip.firstMatch(in: t, range: NSRange(location: 0, length: ns.length))
            let body = m.map { ns.substring(from: $0.range.length) } ?? t
            if allHave { result += body } else if body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { result += body }
            else { result += make(i) + body }
        }
        let whole = NSRange(location: lines.first!.location, length: NSMaxRange(lines.last!) - lines.first!.location)
        replace(whole, with: result, select: NSRange(location: whole.location, length: (result as NSString).length - (result.hasSuffix("\n") ? 1 : 0)))
    }

    private static let anyPrefix = try! NSRegularExpression(pattern: #"^(?:#{1,6}[ \t]+|>[ \t]?|[-*+][ \t]+(?:\[[ xX]\][ \t]+)?|\d{1,9}[.)][ \t]+)"#)

    @objc func twofoldHeading(_ sender: NSMenuItem) {
        let level = sender.tag
        let strip = try! NSRegularExpression(pattern: #"^#{1,6}[ \t]+"#)
        let s = string as NSString
        let lines = selectedLines()
        var result = ""
        for r in lines {
            let t = s.substring(with: r) as NSString
            let m = strip.firstMatch(in: t as String, range: NSRange(location: 0, length: t.length))
            let body = m.map { t.substring(from: $0.range.length) } ?? (t as String)
            result += level == 0 ? body : String(repeating: "#", count: level) + " " + body
        }
        let whole = NSRange(location: lines.first!.location, length: NSMaxRange(lines.last!) - lines.first!.location)
        replace(whole, with: result)
    }

    @objc func twofoldQuote(_ sender: Any?) {
        setLinePrefix({ _ in "> " }, strip: try! NSRegularExpression(pattern: #"^>[ \t]?"#))
    }
    @objc func twofoldBulletList(_ sender: Any?) {
        setLinePrefix({ _ in "- " }, strip: try! NSRegularExpression(pattern: #"^[-*+][ \t]+(?!\[[ xX]\])"#))
    }
    @objc func twofoldNumberedList(_ sender: Any?) {
        setLinePrefix({ "\($0 + 1). " }, strip: try! NSRegularExpression(pattern: #"^\d{1,9}[.)][ \t]+"#))
    }
    @objc func twofoldTaskList(_ sender: Any?) {
        setLinePrefix({ _ in "- [ ] " }, strip: try! NSRegularExpression(pattern: #"^[-*+][ \t]+\[[ xX]\][ \t]+"#))
    }

    @objc func twofoldToggleTask(_ sender: Any?) {
        let s = string as NSString
        for r in selectedLines().reversed() {
            let t = s.substring(with: r)
            guard let m = Self.listPrefix.firstMatch(in: t, range: NSRange(location: 0, length: (t as NSString).length)),
                  m.range(at: 6).location != NSNotFound else { continue }
            let mark = NSRange(location: r.location + m.range(at: 6).location + 1, length: 1)
            replace(mark, with: s.substring(with: mark) == " " ? "x" : " ", select: selectedRange())
        }
    }

    private func insertBlock(_ block: String, caretOffset: Int? = nil) {
        let s = string as NSString
        let sel = selectedRange()
        let lineStart = s.lineRange(for: NSRange(location: sel.location, length: 0)).location
        var text = block
        if sel.location > lineStart { text = "\n\n" + text }
        else if lineStart > 0 && s.character(at: lineStart - 1) == 10 && lineStart > 1 && s.character(at: lineStart - 2) != 10 { text = "\n" + text }
        let caret = caretOffset.map { sel.location + (text as NSString).length - (block as NSString).length + $0 }
        replace(sel, with: text, select: caret.map { NSRange(location: $0, length: 0) })
    }

    @objc func twofoldInsertTable(_ sender: Any?) {
        insertBlock("| Column 1 | Column 2 | Column 3 |\n|----------|----------|----------|\n|          |          |          |\n", caretOffset: 2)
    }
    @objc func twofoldInsertCodeBlock(_ sender: Any?) {
        let selected = (string as NSString).substring(with: selectedRange())
        insertBlock("```\n\(selected)\(selected.hasSuffix("\n") || selected.isEmpty ? "" : "\n")```\n", caretOffset: 3)
    }
    @objc func twofoldInsertRule(_ sender: Any?) { insertBlock("---\n") }

    @objc func twofoldInsertImage(_ sender: Any?) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        panel.allowsMultipleSelection = true
        guard let window else { return }
        panel.beginSheetModal(for: window) { [weak self] response in
            guard response == .OK, let self else { return }
            let links = panel.urls.map { self.markdownLink(for: $0) }.joined(separator: "\n")
            self.insertText(links, replacementRange: self.selectedRange())
        }
    }

    // MARK: Dropping files in writes a link to them

    private func markdownLink(for url: URL) -> String {
        let name = url.deletingPathExtension().lastPathComponent
        let path = editor?.relativePath(to: url) ?? url.path
        let target = path.replacingOccurrences(of: " ", with: "%20").replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29")
        let isImage = FileSchemeHandler.allowed.contains(url.pathExtension.lowercased())
        return isImage ? "![\(name)](\(target))" : "[\(name)](\(target))"
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        if let urls = sender.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !urls.isEmpty {
            let point = convert(sender.draggingLocation, from: nil)
            let index = characterIndexForInsertion(at: point)
            let links = urls.map { markdownLink(for: $0) }.joined(separator: "\n")
            replace(NSRange(location: index, length: 0), with: links)
            return true
        }
        return super.performDragOperation(sender)
    }
}

/// Owns the editor's text view and keeps it attached to the document's text.
final class EditorController: NSObject, NSTextViewDelegate {
    let scrollView = NSScrollView()
    let textView: EditorTextView
    let highlighter: MarkdownHighlighter
    private weak var storage: NSTextStorage?
    private let layoutManager = NSLayoutManager()
    private var lineIndexCache: LineIndex?
    weak var document: MarkdownDocument?
    var onScroll: ((Double) -> Void)?
    var onUserAct: (() -> Void)?
    var muteScrollUntil = Date.distantPast

    init(document: MarkdownDocument) {
        self.document = document
        storage = document.storage
        highlighter = MarkdownHighlighter(fontSize: CGFloat(Prefs.editorFontSize))
        layoutManager.allowsNonContiguousLayout = true
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        document.storage.addLayoutManager(layoutManager)
        textView = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        super.init()
        textView.editor = self
        textView.delegate = self

        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.isContinuousSpellCheckingEnabled = Prefs.spellCheck
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.drawsBackground = true
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 26, height: 22)
        textView.typingAttributes = highlighter.baseAttributes
        textView.registerForDraggedTypes([.fileURL])

        scrollView.documentView = textView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(self, selector: #selector(clipViewMoved),
                                               name: NSView.boundsDidChangeNotification, object: scrollView.contentView)

        highlighter.visibleRange = { [weak self] in self?.visibleCharacterRange() }
        highlighter.attach(to: document.storage)
    }

    func tearDown() {
        NotificationCenter.default.removeObserver(self)
        highlighter.detach()
        storage?.removeLayoutManager(layoutManager)
    }

    func applyPrefs() {
        highlighter.setFontSize(CGFloat(Prefs.editorFontSize))
        textView.typingAttributes = highlighter.baseAttributes
        textView.isContinuousSpellCheckingEnabled = Prefs.spellCheck
    }

    func textChanged() { lineIndexCache = nil }

    private var lineIndex: LineIndex {
        if let cached = lineIndexCache { return cached }
        let index = LineIndex(textView.string as NSString)
        lineIndexCache = index
        return index
    }

    private func visibleCharacterRange() -> NSRange? {
        guard let container = textView.textContainer else { return nil }
        var rect = scrollView.contentView.bounds
        rect.origin.y -= textView.textContainerOrigin.y
        let glyphs = layoutManager.glyphRange(forBoundingRectWithoutAdditionalLayout: rect, in: container)
        return layoutManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
    }

    @objc private func clipViewMoved() {
        guard Date() >= muteScrollUntil else { return }
        onScroll?(topLine())
    }

    /// The line at the top of the editor, with a fraction for how far down that line is.
    func topLine() -> Double {
        guard let container = textView.textContainer, layoutManager.numberOfGlyphs > 0 else { return 0 }
        let y = max(0, scrollView.contentView.bounds.minY - textView.textContainerOrigin.y)
        let glyph = layoutManager.glyphIndex(for: NSPoint(x: 0, y: y), in: container)
        let character = layoutManager.characterIndexForGlyph(at: glyph)
        let index = lineIndex
        let line = index.line(at: character)
        let rect = rectForLine(line, index: index, container: container)
        guard rect.height > 0 else { return Double(line) }
        return Double(line) + Double(min(1, max(0, (y - rect.minY) / rect.height)))
    }

    private func rectForLine(_ line: Int, index: LineIndex, container: NSTextContainer) -> NSRect {
        let start = index.offset(ofLine: line)
        let end = max(start, index.offset(ofLine: line + 1))
        let length = (textView.string as NSString).length
        let range = NSRange(location: min(start, length), length: max(0, min(end, length) - min(start, length)))
        let glyphs = layoutManager.glyphRange(forCharacterRange: range.length > 0 ? range : NSRange(location: range.location, length: 0), actualCharacterRange: nil)
        if glyphs.length == 0 {
            let g = min(layoutManager.glyphIndexForCharacter(at: min(range.location, max(0, length - 1))), max(0, layoutManager.numberOfGlyphs - 1))
            return layoutManager.lineFragmentRect(forGlyphAt: g, effectiveRange: nil)
        }
        return layoutManager.boundingRect(forGlyphRange: glyphs, in: container)
    }

    func scroll(toLine line: Double) {
        guard let container = textView.textContainer else { return }
        let index = lineIndex
        let whole = max(0, min(Int(line), index.count - 1))
        let rect = rectForLine(whole, index: index, container: container)
        let y = rect.minY + rect.height * CGFloat(line - Double(whole)) + textView.textContainerOrigin.y
        muteScrollUntil = Date().addingTimeInterval(0.2)
        scrollView.contentView.scroll(to: NSPoint(x: 0, y: max(0, y)))
        scrollView.reflectScrolledClipView(scrollView.contentView)
    }

    /// Put the caret at the start of a line and show it.
    func select(line: Int) {
        let index = lineIndex
        let location = index.offset(ofLine: max(0, min(line, index.count - 1)))
        textView.setSelectedRange(NSRange(location: location, length: 0))
        scroll(toLine: Double(max(0, line - 2)))
    }

    func currentLine() -> Int {
        lineIndex.line(at: textView.selectedRange().location)
    }

    /// No red underlines inside code, web addresses or HTML tags.
    func textView(_ textView: NSTextView, shouldSetSpellingState value: Int, range: NSRange) -> Int {
        guard value != 0, let storage = textView.textStorage, range.location < storage.length else { return value }
        return storage.attribute(MarkdownHighlighter.noSpell, at: range.location, effectiveRange: nil) == nil ? value : 0
    }

    func relativePath(to url: URL) -> String {
        guard let folder = document?.fileURL?.deletingLastPathComponent().standardizedFileURL.pathComponents else { return url.path }
        let target = url.standardizedFileURL.pathComponents
        var common = 0
        while common < folder.count, common < target.count, folder[common] == target[common] { common += 1 }
        if common <= 1 { return url.path }
        let ups = Array(repeating: "..", count: folder.count - common)
        return (ups + target[common...]).joined(separator: "/")
    }
}
