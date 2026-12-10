import AppKit
import JavaScriptCore
import TwofoldCore
import WebKit

/// `2fold --selftest` (or `./build.sh --selftest`): checks the parts that are easy to get
/// subtly wrong, without opening a window. Prints PASS/FAIL per check; exits 1 on any FAIL.
enum SelfTest {
    private static var failures = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        print((ok ? "PASS  " : "FAIL  ") + name + (ok ? "" : "\n      got: " + detail()))
        if !ok { failures += 1 }
    }

    /// An editor holding `text`, with the caret where "|" is (or "[" ... "]" selected).
    private static func editor(_ text: String) -> EditorTextView {
        var plain = text
        var selection = NSRange(location: 0, length: 0)
        if let open = plain.range(of: "«"), let close = plain.range(of: "»") {
            let start = plain.distance(from: plain.startIndex, to: open.lowerBound)
            let end = plain.distance(from: plain.startIndex, to: close.lowerBound) - 1
            plain = plain.replacingOccurrences(of: "«", with: "").replacingOccurrences(of: "»", with: "")
            selection = NSRange(location: start, length: end - start)
        } else if let caret = plain.range(of: "|") {
            selection = NSRange(location: plain.distance(from: plain.startIndex, to: caret.lowerBound), length: 0)
            plain = plain.replacingOccurrences(of: "|", with: "")
        }
        let storage = NSTextStorage(string: plain)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 600, height: 1_000_000))
        layout.addTextContainer(container)
        let view = EditorTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), textContainer: container)
        view.isRichText = false
        view.allowsUndo = true
        view.setSelectedRange(selection)
        return view
    }

    static func run() -> Int32 {
        _ = NSApplication.shared
        print("2fold self-test\n")

        // Lists and quotes continue on Return; an empty item ends the list.
        let returns: [(String, String, String)] = [
            ("Return continues a bullet list", "- one|", "- one\n- "),
            ("Return continues a numbered list", "1. one|", "1. one\n2. "),
            ("Return continues a task list, unticked", "- [x] done|", "- [x] done\n- [ ] "),
            ("Return on an empty item ends the list", "- one\n- |", "- one\n"),
            ("Return continues a quote", "> quote|", "> quote\n> "),
            ("Return keeps a nested item's indent", "  - nested|", "  - nested\n  - "),
            ("Return in the middle of a paragraph is ordinary", "plain| text", "plain\n text")
        ]
        for (name, input, expected) in returns {
            let view = editor(input)
            view.insertNewline(nil)
            check(name, view.string == expected, view.string.debugDescription)
        }

        var view = editor("- a\n- b|")
        view.insertTab(nil)
        check("Tab moves a list item in", view.string == "- a\n  - b", view.string.debugDescription)
        view.insertBacktab(nil)
        check("Shift-Tab moves it back out", view.string == "- a\n- b", view.string.debugDescription)

        view = editor("a «word» b")
        view.twofoldBold(nil)
        check("⌘B wraps the selection in **", view.string == "a **word** b", view.string.debugDescription)
        view.twofoldBold(nil)
        check("⌘B again unwraps it", view.string == "a word b", view.string.debugDescription)

        view = editor("«Title»")
        let h2 = NSMenuItem()
        h2.tag = 2
        view.twofoldHeading(h2)
        check("Heading 2 adds ##", view.string == "## Title", view.string.debugDescription)

        // Ticking a box from the reading view edits the right line, and can be undone.
        let doc = MarkdownDocument()
        doc.storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "# Tasks\n- [ ] first\n- [x] second\n")
        let undo = doc.undoManager!
        undo.groupsByEvent = false  // in the app each click is its own step; here, say so
        for line in [1, 2] {
            undo.beginUndoGrouping()
            doc.toggleTask(atLine: line)
            undo.endUndoGrouping()
        }
        check("Ticking boxes changes only their lines", doc.text == "# Tasks\n- [x] first\n- [ ] second\n", doc.text.debugDescription)
        undo.undo()
        check("Undo puts the last tick back", doc.text == "# Tasks\n- [x] first\n- [x] second\n", doc.text.debugDescription)
        doc.toggleTask(atLine: 0)
        check("A line without a box is left alone", doc.text.hasPrefix("# Tasks\n"), doc.text.debugDescription)

        // Files come back exactly as they were found.
        let crlf = Data("one\r\ntwo\r\n".utf8)
        let (crlfText, crlfCoding) = TextCoding.decode(crlf)
        check("Windows line endings read as plain lines", crlfText == "one\ntwo\n", crlfText.debugDescription)
        check("…and are written back the same way", crlfCoding.encode(crlfText) == crlf)
        let bom = Data([0xEF, 0xBB, 0xBF]) + Data("hi".utf8)
        let (bomText, bomCoding) = TextCoding.decode(bom)
        check("A UTF-8 byte-order mark is kept", bomText == "hi" && bomCoding.encode(bomText) == bom)
        let latin = Data([0x63, 0x61, 0x66, 0xE9])  // "café" in Windows Latin
        let (latinText, latinCoding) = TextCoding.decode(latin)
        check("Old Windows Latin files are read", latinText == "café", latinText.debugDescription)
        check("…and Arabic typed into one saves as UTF-8", String(data: latinCoding.encode("café مرحبا"), encoding: .utf8) == "café مرحبا")

        // The contents list.
        let outline = MarkdownOutline.headings(in: """
        ---
        title: x
        ---
        # One #
        ```
        # not a heading
        ```
        Two
        ===
        > ## Quoted
        ### **Three** and `code`
        """)
        check("Contents: headings found, code and settings skipped",
              outline.map(\.text) == ["One", "Two", "Quoted", "Three and code"], "\(outline.map(\.text))")
        check("Contents: line numbers", outline.map(\.line) == [3, 7, 9, 10], "\(outline.map(\.line))")
        check("Word count works in any script", WordCount.count("don't well-known Arabic كلمة عربية - x" as NSString) == 6,
              "\(WordCount.count("don't well-known Arabic كلمة عربية - x" as NSString))")
        let index = LineIndex("a\nbb\n\nccc" as NSString)
        check("Line index", index.count == 4 && index.offset(ofLine: 2) == 5 && index.line(at: 7) == 3)

        renderer()
        menuCommands()
        updates()

        print(failures == 0 ? "\nAll checks passed." : "\n\(failures) check(s) failed.")
        return failures == 0 ? 0 : 1
    }

    /// The updater's parts that need no internet: version order, the update file, the key.
    private static func updates() {
        check("Versions compare number by number",
              VersionNumber.compare("1.10", "1.9") == 1 && VersionNumber.compare("1.1", "1.1.0") == 0
                && VersionNumber.compare("1.0", "1.1") == -1)
        let json = #"{"version":"1.2","notes":["A line"],"mac":{"url":"https://github.com/Ava-AgentOne/2fold/releases/download/v1.2/2fold-1.2.zip","sha256":"ab","size":3,"signature":"c2ln"}}"#
        let feed = try? JSONDecoder().decode(UpdateFeed.self, from: Data(json.utf8))
        check("The update file (latest.json) reads",
              feed?.version == "1.2" && feed?.notes == ["A line"] && feed?.mac.size == 3 && feed?.minimumSystemVersion == nil,
              String(describing: feed))
        check("This copy carries the release key (it can check updates)", Updater.releaseKey() != nil)
    }

    /// `2fold --check-update`: reads the release feed once (or `--test-update-feed <url>`) and
    /// prints what it found.
    static func checkUpdate() -> Never {
        _ = NSApplication.shared
        Task { @MainActor in
            let updater = Updater()
            let found = await updater.check()
            if case .failed(let message) = updater.checkState {
                print("Check failed: \(message)")
            } else if found, let release = updater.release {
                print("Newer version \(release.version) (this copy is \(updater.currentVersion))")
                print("Notes   " + release.notes.joined(separator: " | "))
                print("File    \(release.mac.url)")
                print("        \(release.mac.size ?? 0) bytes, SHA-256 \(release.mac.sha256)")
            } else {
                print("No newer version (this copy is \(updater.currentVersion))")
            }
            print("Release key in this copy: \(Updater.releaseKey() == nil ? "missing" : "present")")
            exit(0)
        }
        RunLoop.main.run()
        exit(0)
    }

    /// Every menu command 2fold adds has to reach 2fold. Menu items find their handler by
    /// name, asking the text, the window and the app before 2fold's own code, so if AppKit
    /// already knows a command by that name it answers first. View ▸ Appearance was once
    /// called setAppearance:, AppKit's own name for the app's look: choosing Dark handed the
    /// app a menu item as its look, and every window opened after that failed to draw.
    private static func menuCommands() {
        _ = NSApplication.shared   // the menu builder registers the Services/Window/Help menus with it
        let ours: [AnyClass] = [AppDelegate.self, DocumentWindowController.self, ContentViewController.self,
                                SidebarController.self, MarkdownDocument.self]
        let askedFirst: [AnyClass] = [NSApplication.self, NSWindow.self, NSView.self, NSTextView.self, WKWebView.self]
        func declares(_ cls: AnyClass, _ action: Selector) -> Bool {
            var count: UInt32 = 0
            guard let methods = class_copyMethodList(cls, &count) else { return false }
            defer { free(methods) }
            return (0..<Int(count)).contains { method_getName(methods[$0]) == action }
        }
        var commands = 0
        var clashes: [String] = []
        func walk(_ menu: NSMenu) {
            for item in menu.items {
                if let sub = item.submenu { walk(sub) }
                guard let action = item.action, item.target == nil else { continue }
                // 2fold's own command: written in one of its classes, not an AppKit one it overrides.
                let own = ours.contains { declares($0, action) && !class_respondsToSelector(class_getSuperclass($0), action) }
                guard own else { continue }
                commands += 1
                if let taker = askedFirst.first(where: { class_respondsToSelector($0, action) }) {
                    clashes.append("\(NSStringFromSelector(action)) is answered by \(taker)")
                }
            }
        }
        walk(MainMenu.build())
        check("Menu commands don't share a name AppKit answers first (\(commands) checked)",
              commands > 10 && clashes.isEmpty,
              clashes.isEmpty ? "only \(commands) of 2fold's own commands found" : clashes.joined(separator: "; "))
    }

    /// The Markdown drawing code, run the way the Finder preview runs it.
    private static func renderer() {
        let web = Bundle.main.resourceURL!.appendingPathComponent("Web")
        guard FileManager.default.fileExists(atPath: web.path), let js = JSContext() else {
            check("Renderer files are inside the app", false, web.path)
            return
        }
        var problem: String?
        js.exceptionHandler = { _, e in problem = e?.toString() }
        for file in ["vendor/markdown-it.min.js", "vendor/markdown-it-footnote.min.js", "vendor/markdown-it-deflist.min.js",
                     "vendor/markdown-it-mark.min.js", "vendor/markdown-it-sub.min.js", "vendor/markdown-it-sup.min.js",
                     "vendor/markdown-it-emoji.min.js", "vendor/katex/katex.min.js", "vendor/hljs/highlight.min.js",
                     "vendor/hljs/languages.min.js", "twofold-render.js"] {
            js.evaluateScript((try? String(contentsOf: web.appendingPathComponent(file), encoding: .utf8)) ?? "")
        }
        check("Renderer loads", problem == nil, problem ?? "")
        func render(_ text: String) -> String {
            js.objectForKeyedSubscript("TwofoldRender").objectForKeyedSubscript("render")
                .call(withArguments: [text, [:]]).objectForKeyedSubscript("html").toString() ?? ""
        }
        let tour = Bundle.main.url(forResource: "Feature Tour", withExtension: "md").flatMap { try? String(contentsOf: $0, encoding: .utf8) } ?? ""
        let html = render(tour)
        check("Tour: tables", html.contains("<table"))
        check("Tour: maths", html.contains("class=\"katex"))
        check("Tour: notes", html.contains("twofold-alert-tip") && html.contains("twofold-alert-caution"))
        check("Tour: tick boxes", html.contains("class=\"twofold-task\""))
        check("Tour: diagram", html.contains("twofold-mermaid"))
        check("Tour: Arabic list runs right to left", html.range(of: #"<ul[^>]*dir="rtl""#, options: .regularExpression) != nil)
        check("Tour: English lists stay left to right", html.range(of: #"<ul[^>]*dir="ltr""#, options: .regularExpression) != nil)
        check("Tour: Arabic heading keeps an Arabic link name", html.contains("id=\"العربية\""))
        check("Tour: footnotes", html.contains("footnote"))

        let hostile = render("""
        <img src=x onerror="alert(1)"> <a href="javascript:alert(1)">a</a> <a href="jav&#x61;script:x">b</a>
        <script>alert(1)</script><iframe src="https://example.com"></iframe>
        <div style="position:fixed" class="twofold-task" data-line="3">ok</div>
        """)
        check("Raw HTML: no script, frames, handlers or javascript links",
              !hostile.contains("<script") && !hostile.contains("<iframe") && !hostile.contains("onerror")
                && !hostile.contains("javascript") && !hostile.contains("jav&#x61;"), hostile)
        check("Raw HTML: no borrowed styles or 2fold classes", !hostile.contains("style=") && !hostile.contains("twofold-task"), hostile)
        check("Prices are not maths", !render("It costs $5 and $10.").contains("katex"))
        check("Shell variables are not maths", !render("Set $HOME/$USER first.").contains("katex"))
        check("--install stays --install", render("Run ./build.sh --install now.").contains("--install"))
        check("File names are not web links", !render("Open README.md and sync.py").contains("<a "))
        let picture = render("""
        <picture>
          <source media="(prefers-color-scheme: dark)" srcset="Design/wordmark-dark.png">
          <img src="Design/wordmark-light.png" alt="2fold" width="300">
        </picture>
        """)
        check("Light/dark logos (<picture>) survive the HTML filter",
              picture.contains("<picture>") && picture.contains("srcset=\"Design/wordmark-dark.png\"")
                && picture.contains("media=\"(prefers-color-scheme: dark)\"") && picture.contains("width=\"300\""), picture)
    }
}
