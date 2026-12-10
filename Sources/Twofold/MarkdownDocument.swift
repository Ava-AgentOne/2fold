import AppKit
import TwofoldCore

extension Notification.Name {
    /// The whole text was swapped (the file changed on disk, or a revert).
    static let twofoldTextReplaced = Notification.Name("TwofoldTextReplaced")
    /// The file changed on disk while there were edits not yet saved.
    static let twofoldFileConflict = Notification.Name("TwofoldFileConflict")
}

/// One Markdown file. The text lives in `storage`, which the editor shows directly.
@objc(TwofoldDocument)
final class MarkdownDocument: NSDocument {
    let storage = NSTextStorage()
    private(set) var coding = TextCoding()
    private var watcher: FileWatcher?
    /// Set when a link asks for a spot in this file before its window is ready.
    var pendingFragment: String?
    /// The file changed on disk while there were unsaved edits.
    private(set) var hasConflict = false

    var text: String { storage.string }

    override class var autosavesInPlace: Bool { true }
    override class func canConcurrentlyReadDocuments(ofType typeName: String) -> Bool { false }

    override func makeWindowControllers() {
        addWindowController(DocumentWindowController())
    }

    var windowController: DocumentWindowController? { windowControllers.first as? DocumentWindowController }

    // MARK: Reading and writing

    override func read(from data: Data, ofType typeName: String) throws {
        let (text, coding) = TextCoding.decode(data)
        self.coding = coding
        setText(text)
    }

    override func data(ofType typeName: String) throws -> Data {
        coding.encode(storage.string)
    }

    override func save(to url: URL, ofType typeName: String, for saveOperation: NSDocument.SaveOperationType,
                       completionHandler: @escaping (Error?) -> Void) {
        super.save(to: url, ofType: typeName, for: saveOperation) { [weak self] error in
            if error == nil { self?.hasConflict = false }
            completionHandler(error)
        }
    }

    private func setText(_ text: String) {
        storage.beginEditing()
        storage.replaceCharacters(in: NSRange(location: 0, length: storage.length), with: text)
        storage.endEditing()
    }

    // MARK: Changes made by other apps

    override var fileURL: URL? {
        didSet {
            guard fileURL != oldValue else { return }
            if watcher == nil, fileURL != nil {
                watcher = FileWatcher(url: { [weak self] in self?.fileURL }) { [weak self] in self?.checkDisk() }
            } else {
                watcher?.restart()
            }
        }
    }

    override func presentedItemDidChange() {
        // 2fold decides for itself whether to reload or ask (see checkDisk).
        DispatchQueue.main.async { [weak self] in self?.checkDisk() }
    }

    override func close() {
        watcher?.stop()
        watcher = nil
        super.close()
    }

    /// Look at the file on disk. Unchanged: nothing. Changed and no unsaved edits here:
    /// show the new text at once. Changed while there are unsaved edits: ask.
    func checkDisk() {
        guard let url = fileURL, !hasConflict else { return }
        guard let attributes = try? FileManager.default.attributesOfItem(atPath: url.path) else { return }
        let modified = attributes[.modificationDate] as? Date
        if let modified, let known = fileModificationDate, modified == known { return }
        guard let data = try? Data(contentsOf: url) else { return }
        let (newText, newCoding) = TextCoding.decode(data)
        if newText == storage.string {
            fileModificationDate = modified
            return
        }
        if isDocumentEdited {
            hasConflict = true
            NotificationCenter.default.post(name: .twofoldFileConflict, object: self)
            return
        }
        coding = newCoding
        undoManager?.removeAllActions()
        setText(newText)
        fileModificationDate = modified
        updateChangeCount(.changeCleared)
        NotificationCenter.default.post(name: .twofoldTextReplaced, object: self)
    }

    /// The answer to the conflict question: take the disk version, or keep this one.
    func resolveConflict(reload: Bool) {
        hasConflict = false
        guard let url = fileURL else { return }
        let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
        if reload, let data = try? Data(contentsOf: url) {
            let (newText, newCoding) = TextCoding.decode(data)
            coding = newCoding
            undoManager?.removeAllActions()
            setText(newText)
            fileModificationDate = modified
            updateChangeCount(.changeCleared)
            NotificationCenter.default.post(name: .twofoldTextReplaced, object: self)
        } else {
            // Keep ours: the next save writes it over the disk version without asking again.
            fileModificationDate = modified
            updateChangeCount(.changeDone)
        }
    }

    // MARK: Edits that come from the reading view

    /// Tick or untick the task box on a line ("- [ ]" <-> "- [x]").
    func toggleTask(atLine line: Int) {
        let s = storage.string as NSString
        let index = LineIndex(s)
        guard line >= 0, line < index.count else { return }
        let lineRange = s.lineRange(for: NSRange(location: index.offset(ofLine: line), length: 0))
        let lineText = s.substring(with: lineRange) as NSString
        guard let regex = try? NSRegularExpression(pattern: #"^\s*(?:>\s*)*(?:[-*+]|\d{1,9}[.)])\s+\[([ xX])\]"#),
              let match = regex.firstMatch(in: lineText as String, range: NSRange(location: 0, length: lineText.length))
        else { return }
        let mark = match.range(at: 1)
        let replacement = lineText.substring(with: mark) == " " ? "x" : " "
        replace(NSRange(location: lineRange.location + mark.location, length: 1), with: replacement,
                actionName: replacement == "x" ? "Tick Task" : "Untick Task")
    }

    /// An undoable edit made outside the editor.
    func replace(_ range: NSRange, with string: String, actionName: String) {
        if let editor = windowController?.contentVC.editorIfLoaded?.textView {
            guard editor.shouldChangeText(in: range, replacementString: string) else { return }
            storage.replaceCharacters(in: range, with: string)
            editor.didChangeText()
            undoManager?.setActionName(actionName)
            return
        }
        let old = storage.attributedSubstring(from: range).string
        storage.replaceCharacters(in: range, with: string)
        let newRange = NSRange(location: range.location, length: (string as NSString).length)
        undoManager?.registerUndo(withTarget: self) { doc in
            doc.replace(newRange, with: old, actionName: actionName)
        }
        undoManager?.setActionName(actionName)
    }

    /// A link asked for a spot in this file (#heading).
    func jump(toFragment fragment: String) {
        if let wc = windowController, wc.isWindowLoaded, wc.contentVC.hasLoaded {
            wc.contentVC.jump(toFragment: fragment)
        } else {
            pendingFragment = fragment
        }
    }

    // MARK: Menu commands handled here

    override func printDocument(_ sender: Any?) {
        windowController?.contentVC.printDocument()
    }
}
