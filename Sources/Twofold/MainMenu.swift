import AppKit

/// The menu bar, built in code.
enum MainMenu {
    private static func item(_ title: String, _ action: Selector?, _ key: String = "",
                             _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.keyEquivalentModifierMask = modifiers
        item.tag = tag
        return item
    }

    private static func menu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        let sub = NSMenu(title: title)
        items.forEach(sub.addItem)
        top.submenu = sub
        return top
    }

    static func build() -> NSMenu {
        let bar = NSMenu()

        // 2fold
        let services = NSMenu(title: "Services")
        let servicesItem = item("Services", nil)
        servicesItem.submenu = services
        NSApp.servicesMenu = services
        bar.addItem(menu("2fold", [
            item("About 2fold", #selector(AppDelegate.showAbout(_:))),
            item("Check for Updates…", #selector(AppDelegate.checkForUpdates(_:))),
            .separator(),
            item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
            item("Make 2fold the Default for Markdown Files…", #selector(AppDelegate.makeDefaultApp(_:))),
            .separator(),
            servicesItem,
            .separator(),
            item("Hide 2fold", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            .separator(),
            item("Quit 2fold", #selector(NSApplication.terminate(_:)), "q")
        ]))

        // File
        let recent = item("Open Recent", nil)
        let recentMenu = NSMenu(title: "Open Recent")
        recentMenu.addItem(item("Clear Menu", #selector(NSDocumentController.clearRecentDocuments(_:))))
        recent.submenu = recentMenu
        bar.addItem(menu("File", [
            item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
            recent,
            .separator(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Save…", #selector(NSDocument.save(_:)), "s"),
            item("Duplicate", #selector(NSDocument.duplicate(_:)), "s", [.command, .shift]),
            item("Rename…", #selector(NSDocument.rename(_:))),
            item("Move To…", #selector(NSDocument.move(_:))),
            item("Revert to Saved", #selector(NSDocument.revertToSaved(_:))),
            .separator(),
            item("Export as PDF…", #selector(DocumentWindowController.exportPDF(_:)), "e", [.command, .shift]),
            .separator(),
            item("Show in Finder", #selector(DocumentWindowController.revealInFinder(_:)), "r", [.command, .option]),
            item("Copy File Path", #selector(DocumentWindowController.copyFilePath(_:)), "c", [.command, .option, .shift]),
            .separator(),
            item("Page Setup…", #selector(NSDocument.runPageLayout(_:)), "p", [.command, .shift]),
            item("Print…", #selector(NSDocument.printDocument(_:)), "p")
        ]))

        // Edit
        let find = menu("Find", [
            item("Find…", #selector(NSResponder.performTextFinderAction(_:)), "f", tag: NSTextFinder.Action.showFindInterface.rawValue),
            item("Find and Replace…", #selector(NSResponder.performTextFinderAction(_:)), "f", [.command, .option],
                 tag: NSTextFinder.Action.showReplaceInterface.rawValue),
            item("Find Next", #selector(NSResponder.performTextFinderAction(_:)), "g", tag: NSTextFinder.Action.nextMatch.rawValue),
            item("Find Previous", #selector(NSResponder.performTextFinderAction(_:)), "g", [.command, .shift],
                 tag: NSTextFinder.Action.previousMatch.rawValue),
            item("Use Selection for Find", #selector(NSResponder.performTextFinderAction(_:)), "",
                 tag: NSTextFinder.Action.setSearchString.rawValue),
            item("Jump to Selection", #selector(NSTextView.centerSelectionInVisibleArea(_:)), "j")
        ])
        let spelling = menu("Spelling and Grammar", [
            item("Show Spelling and Grammar", #selector(NSText.showGuessPanel(_:)), ":"),
            item("Check Document Now", #selector(NSText.checkSpelling(_:)), ";"),
            .separator(),
            item("Check Spelling While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:))),
            item("Check Grammar With Spelling", #selector(NSTextView.toggleGrammarChecking(_:))),
            item("Correct Spelling Automatically", #selector(NSTextView.toggleAutomaticSpellingCorrection(_:)))
        ])
        let substitutions = menu("Substitutions", [
            item("Show Substitutions", #selector(NSTextView.orderFrontSubstitutionsPanel(_:))),
            .separator(),
            item("Smart Copy/Paste", #selector(NSTextView.toggleSmartInsertDelete(_:))),
            item("Smart Quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))),
            item("Smart Dashes", #selector(NSTextView.toggleAutomaticDashSubstitution(_:))),
            item("Text Replacement", #selector(NSTextView.toggleAutomaticTextReplacement(_:)))
        ])
        let transformations = menu("Transformations", [
            item("Make Upper Case", #selector(NSResponder.uppercaseWord(_:))),
            item("Make Lower Case", #selector(NSResponder.lowercaseWord(_:))),
            item("Capitalise", #selector(NSResponder.capitalizeWord(_:)))
        ])
        let speech = menu("Speech", [
            item("Start Speaking", #selector(NSTextView.startSpeaking(_:))),
            item("Stop Speaking", #selector(NSTextView.stopSpeaking(_:)))
        ])
        bar.addItem(menu("Edit", [
            item("Undo", Selector(("undo:")), "z"),
            item("Redo", Selector(("redo:")), "z", [.command, .shift]),
            .separator(),
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Paste and Match Style", #selector(NSTextView.pasteAsPlainText(_:)), "v", [.command, .option, .shift]),
            item("Delete", #selector(NSText.delete(_:))),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            .separator(),
            find, spelling, substitutions, transformations, speech
        ]))

        // Format (works in the editor)
        let headings = menu("Heading", (1...6).map {
            item("Heading \($0)", #selector(EditorTextView.twofoldHeading(_:)), "\($0)", [.command, .option], tag: $0)
        } + [.separator(), item("Body Text", #selector(EditorTextView.twofoldHeading(_:)), "0", [.command, .option], tag: 0)])
        let insert = menu("Insert", [
            item("Table", #selector(EditorTextView.twofoldInsertTable(_:)), "t", [.command, .option]),
            item("Code Block", #selector(EditorTextView.twofoldInsertCodeBlock(_:)), "c", [.command, .option]),
            item("Horizontal Line", #selector(EditorTextView.twofoldInsertRule(_:))),
            item("Picture…", #selector(EditorTextView.twofoldInsertImage(_:)))
        ])
        bar.addItem(menu("Format", [
            item("Bold", #selector(EditorTextView.twofoldBold(_:)), "b"),
            item("Italic", #selector(EditorTextView.twofoldItalic(_:)), "i"),
            item("Strikethrough", #selector(EditorTextView.twofoldStrike(_:)), "x", [.command, .shift]),
            item("Highlight", #selector(EditorTextView.twofoldHighlight(_:)), "h", [.command, .shift]),
            item("Inline Code", #selector(EditorTextView.twofoldCode(_:)), "k", [.command, .shift]),
            item("Link", #selector(EditorTextView.twofoldLink(_:)), "k"),
            .separator(),
            headings,
            item("Quote", #selector(EditorTextView.twofoldQuote(_:)), "'", [.command, .option]),
            item("Bulleted List", #selector(EditorTextView.twofoldBulletList(_:)), "l", [.command, .shift]),
            item("Numbered List", #selector(EditorTextView.twofoldNumberedList(_:)), "l", [.command, .option]),
            item("Task List", #selector(EditorTextView.twofoldTaskList(_:)), "t", [.command, .shift]),
            item("Tick or Untick Task", #selector(EditorTextView.twofoldToggleTask(_:)), "u", [.command, .shift]),
            .separator(),
            item("Indent", #selector(EditorTextView.twofoldIndent(_:)), "]"),
            item("Outdent", #selector(EditorTextView.twofoldOutdent(_:)), "["),
            .separator(),
            insert
        ]))

        // View
        let appearance = menu("Appearance", [
            item("Match System", #selector(AppDelegate.chooseAppearance(_:)), tag: 0),
            item("Light", #selector(AppDelegate.chooseAppearance(_:)), tag: 1),
            item("Dark", #selector(AppDelegate.chooseAppearance(_:)), tag: 2)
        ])
        let font = menu("Reading Font", [
            item("Sans Serif", #selector(AppDelegate.chooseReadingFont(_:)), tag: 0),
            item("Serif", #selector(AppDelegate.chooseReadingFont(_:)), tag: 1)
        ])
        let width = menu("Page Width", [
            item("Readable", #selector(AppDelegate.choosePageWidth(_:)), tag: 0),
            item("Wide", #selector(AppDelegate.choosePageWidth(_:)), tag: 1),
            item("Full Window", #selector(AppDelegate.choosePageWidth(_:)), tag: 2)
        ])
        let maths = menu("Maths Between $ Signs", [
            item("When the File Has Maths", #selector(AppDelegate.chooseInlineMath(_:)), tag: 0),
            item("Always", #selector(AppDelegate.chooseInlineMath(_:)), tag: 1),
            item("Never", #selector(AppDelegate.chooseInlineMath(_:)), tag: 2)
        ])
        let zoomInPlus = item("Zoom In", #selector(DocumentWindowController.zoomIn(_:)), "+")
        zoomInPlus.isHidden = true
        zoomInPlus.allowsKeyEquivalentWhenHidden = true
        bar.addItem(menu("View", [
            item("Read", #selector(DocumentWindowController.showReadMode(_:)), "1"),
            item("Side by Side", #selector(DocumentWindowController.showSplitMode(_:)), "2"),
            item("Edit", #selector(DocumentWindowController.showEditMode(_:)), "3"),
            item("Switch Between Reading and Editing", #selector(DocumentWindowController.toggleEditing(_:)), "e"),
            item("Side by Side On or Off", #selector(DocumentWindowController.toggleSideBySide(_:)), "e", [.command, .option]),
            .separator(),
            item("Show Sidebar", #selector(NSSplitViewController.toggleSidebar(_:)), "s", [.command, .control]),
            item("Contents", #selector(DocumentWindowController.showContentsList(_:)), "1", [.command, .control]),
            item("Files in This Folder", #selector(DocumentWindowController.showFilesList(_:)), "2", [.command, .control]),
            .separator(),
            item("Zoom In", #selector(DocumentWindowController.zoomIn(_:)), "="),
            zoomInPlus,
            item("Zoom Out", #selector(DocumentWindowController.zoomOut(_:)), "-"),
            item("Actual Size", #selector(DocumentWindowController.zoomReset(_:)), "0"),
            .separator(),
            appearance, font, width, maths,
            item("Keep Single Line Breaks", #selector(AppDelegate.toggleLineBreaks(_:))),
            .separator(),
            item("Reload from Disk", #selector(DocumentWindowController.reloadFromDisk(_:)), "r"),
            .separator(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])
        ]))

        // Window
        let window = menu("Window", [
            item("Minimise", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
            .separator(),
            item("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))
        ])
        bar.addItem(window)
        NSApp.windowsMenu = window.submenu

        // Help
        let help = menu("Help", [
            item("2fold Feature Tour", #selector(AppDelegate.openFeatureTour(_:))),
            item("Open-Source Licences", #selector(AppDelegate.showLicenses(_:)))
        ])
        bar.addItem(help)
        NSApp.helpMenu = help.submenu
        return bar
    }
}
