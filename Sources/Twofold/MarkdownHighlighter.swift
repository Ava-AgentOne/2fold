import AppKit

/// Colours Markdown in the editor while you type. The paragraph being edited is redone at
/// once; the rest of a big file is done in the background, a slice at a time, starting
/// with what's on screen, so opening a 1.5 MB file never freezes the window.
final class MarkdownHighlighter: NSObject, NSTextStorageDelegate {
    /// Marks text the spell checker should leave alone: code, web addresses, HTML tags.
    static let noSpell = NSAttributedString.Key("TwofoldNoSpell")
    private weak var storage: NSTextStorage?
    private var theme: Theme
    private var fences: [Fence] = []
    private var frontMatter: NSRange?
    private var pending = IndexSet()
    private var scheduled = false
    /// The part of the text on screen right now; done first.
    var visibleRange: () -> NSRange? = { nil }

    struct Fence: Equatable {
        var range: NSRange       // the whole block, fence lines included
        var openLine: NSRange
        var closeLine: NSRange?
    }

    init(fontSize: CGFloat) {
        theme = Theme(size: fontSize)
        super.init()
    }

    var baseAttributes: [NSAttributedString.Key: Any] { theme.base }

    func attach(to storage: NSTextStorage) {
        self.storage = storage
        storage.delegate = self
        rescan(storage.string as NSString)
        restyleAll()
    }

    func detach() {
        if storage?.delegate === self { storage?.delegate = nil }
        storage = nil
    }

    func setFontSize(_ size: CGFloat) {
        theme = Theme(size: size)
        restyleAll()
    }

    private func restyleAll() {
        guard let storage else { return }
        let all = NSRange(location: 0, length: storage.length)
        storage.beginEditing()
        storage.setAttributes(theme.base, range: all)
        storage.endEditing()
        pending = IndexSet(integersIn: 0..<storage.length)
        schedule()
    }

    // MARK: Typing

    func textStorage(_ textStorage: NSTextStorage, willProcessEditing editedMask: NSTextStorageEditActions,
                     range editedRange: NSRange, changeInLength delta: Int) {
        guard editedMask.contains(.editedCharacters) else { return }
        let s = textStorage.string as NSString
        let oldLength = editedRange.length - delta
        let oldRange = NSRange(location: editedRange.location, length: oldLength)

        // Did this edit touch a code-fence line or the settings block? Then look again at
        // where code blocks start and end, and redo everything that moved in or out of one.
        let touchedFence = fences.contains { NSIntersectionRange($0.openLine, oldRange).length > 0
            || $0.closeLine.map { NSIntersectionRange($0, oldRange).length > 0 || NSMaxRange($0) == oldRange.location } == true
            || NSMaxRange($0.openLine) == oldRange.location }
        shift(at: editedRange.location, oldLength: oldLength, delta: delta)

        let paragraph = s.paragraphRange(for: editedRange)
        let text = s.substring(with: paragraph)
        let nearTop = paragraph.location == 0 || (frontMatter.map { paragraph.location <= NSMaxRange($0) } ?? false)
        if touchedFence || nearTop || text.contains("``") || text.contains("~~~") {
            let oldFences = fences, oldFront = frontMatter
            rescan(s)
            if fences != oldFences || frontMatter != oldFront {
                var changed = IndexSet()
                for f in Set(oldFences.map { $0.range.location }).symmetricDifference(fences.map { $0.range.location }) {
                    changed.insert(f)
                }
                let start = min(paragraph.location, changed.first ?? paragraph.location)
                // Everything from the first change to the end may have moved in or out of code.
                pending.insert(integersIn: start..<s.length)
                schedule()
            }
        }
        style(paragraph, in: textStorage)
        pending.remove(integersIn: paragraph.location..<NSMaxRange(paragraph))
    }

    private func shift(at location: Int, oldLength: Int, delta: Int) {
        if oldLength > 0 { pending.remove(integersIn: location..<(location + oldLength)) }
        pending.shift(startingAt: location + oldLength, by: delta)
        for i in fences.indices {
            fences[i].range = moved(fences[i].range, location, oldLength, delta)
            fences[i].openLine = moved(fences[i].openLine, location, oldLength, delta)
            if let c = fences[i].closeLine { fences[i].closeLine = moved(c, location, oldLength, delta) }
        }
        if let f = frontMatter { frontMatter = moved(f, location, oldLength, delta) }
    }

    private func moved(_ r: NSRange, _ location: Int, _ oldLength: Int, _ delta: Int) -> NSRange {
        if NSMaxRange(r) <= location { return r }
        if r.location >= location + oldLength { return NSRange(location: r.location + delta, length: r.length) }
        return NSRange(location: r.location, length: max(0, r.length + delta))
    }

    // MARK: Background slices

    private func schedule() {
        guard !scheduled else { return }
        scheduled = true
        DispatchQueue.main.async { [weak self] in self?.work() }
    }

    private func work() {
        scheduled = false
        guard let storage, let first = pending.rangeView.first else { return }
        let s = storage.string as NSString
        var start = first.lowerBound
        if let visible = visibleRange(), visible.length > 0 {
            let onScreen = pending.indexRange(in: visible.location..<NSMaxRange(visible))
            if !onScreen.isEmpty { start = pending[onScreen.lowerBound] }
        }
        start = min(start, max(0, s.length - 1))
        guard s.length > 0 else { pending.removeAll(); return }
        let slice = s.paragraphRange(for: NSRange(location: start, length: min(30_000, s.length - start)))
        storage.beginEditing()
        style(slice, in: storage)
        storage.endEditing()
        pending.remove(integersIn: slice.location..<NSMaxRange(slice))
        if !pending.isEmpty { schedule() }
    }

    // MARK: Finding code blocks and the settings block

    private func rescan(_ s: NSString) {
        fences = []
        frontMatter = nil
        let length = s.length
        var location = 0
        var lineNumber = 0
        var open: (start: Int, line: NSRange, char: unichar, count: Int)?
        var firstLineIsDashes = false
        while location < length {
            var lineStart = 0, lineEnd = 0, contentsEnd = 0
            s.getLineStart(&lineStart, end: &lineEnd, contentsEnd: &contentsEnd, for: NSRange(location: location, length: 0))
            let line = NSRange(location: lineStart, length: lineEnd - lineStart)
            let content = NSRange(location: lineStart, length: contentsEnd - lineStart)

            if lineNumber == 0, s.substring(with: content).trimmingCharacters(in: .whitespaces) == "---" {
                firstLineIsDashes = true
            } else if firstLineIsDashes, frontMatter == nil, lineNumber < 400 {
                let t = s.substring(with: content).trimmingCharacters(in: .whitespaces)
                if t == "---" || t == "..." {
                    frontMatter = NSRange(location: 0, length: lineEnd)
                    firstLineIsDashes = false
                }
            }

            if let fence = fenceInfo(s, content) {
                if let o = open {
                    if fence.char == o.char && fence.count >= o.count && !fence.hasInfo {
                        fences.append(Fence(range: NSRange(location: o.start, length: lineEnd - o.start), openLine: o.line, closeLine: line))
                        open = nil
                    }
                } else if frontMatter != nil || !firstLineIsDashes {
                    open = (lineStart, line, fence.char, fence.count)
                }
            }
            location = lineEnd
            lineNumber += 1
            if lineEnd == lineStart { break }
        }
        if let o = open {
            fences.append(Fence(range: NSRange(location: o.start, length: length - o.start), openLine: o.line, closeLine: nil))
        }
        if let fm = frontMatter, fm.length == 0 { frontMatter = nil }
    }

    private func fenceInfo(_ s: NSString, _ content: NSRange) -> (char: unichar, count: Int, hasInfo: Bool)? {
        var i = content.location
        let end = NSMaxRange(content)
        var spaces = 0
        while i < end, s.character(at: i) == 32, spaces < 4 { i += 1; spaces += 1 }
        guard spaces <= 3, i < end else { return nil }
        let c = s.character(at: i)
        guard c == 96 || c == 126 else { return nil }  // ` or ~
        var count = 0
        while i < end, s.character(at: i) == c { i += 1; count += 1 }
        guard count >= 3 else { return nil }
        let rest = s.substring(with: NSRange(location: i, length: end - i)).trimmingCharacters(in: .whitespaces)
        if c == 96 && rest.contains("`") { return nil }
        return (c, count, !rest.isEmpty)
    }

    // MARK: Styling one range

    private func style(_ range: NSRange, in ts: NSTextStorage) {
        guard range.length > 0 else { return }
        let string = ts.string
        ts.setAttributes(theme.base, range: range)

        for rule in Rules.all {
            rule.regex.enumerateMatches(in: string, options: [], range: range) { match, _, _ in
                if let match { rule.apply(match, ts, theme) }
            }
        }

        for f in fences where NSIntersectionRange(f.range, range).length > 0 {
            let inside = NSIntersectionRange(f.range, range)
            ts.setAttributes(theme.codeBlock, range: inside)
            for marker in [f.openLine, f.closeLine].compactMap({ $0 }) {
                let r = NSIntersectionRange(marker, range)
                if r.length > 0 { ts.addAttribute(.foregroundColor, value: theme.syntax, range: r) }
            }
        }
        if let fm = frontMatter {
            let r = NSIntersectionRange(fm, range)
            if r.length > 0 { ts.setAttributes(theme.frontMatter, range: r) }
        }
    }

    // MARK: Look

    struct Theme {
        let size: CGFloat
        let font: NSFont
        let base: [NSAttributedString.Key: Any]
        let codeBlock: [NSAttributedString.Key: Any]
        let frontMatter: [NSAttributedString.Key: Any]
        let syntax = NSColor.tertiaryLabelColor
        let accent = NSColor.controlAccentColor
        let quote = NSColor.secondaryLabelColor
        let link = NSColor.linkColor
        let inlineCode = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.48, blue: 0.62, alpha: 1) : NSColor(srgbRed: 0.78, green: 0.15, blue: 0.38, alpha: 1) }
        let mark = NSColor(name: nil) { $0.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            ? NSColor(srgbRed: 1.0, green: 0.84, blue: 0.04, alpha: 0.28) : NSColor(srgbRed: 1.0, green: 0.93, blue: 0.55, alpha: 1) }

        init(size: CGFloat) {
            self.size = size
            font = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineHeightMultiple = 1.22
            paragraph.baseWritingDirection = .natural
            paragraph.alignment = .natural
            base = [.font: font, .foregroundColor: NSColor.textColor, .paragraphStyle: paragraph]
            codeBlock = [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph,
                         MarkdownHighlighter.noSpell: true]
            frontMatter = [.font: font, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: paragraph,
                           MarkdownHighlighter.noSpell: true]
        }

        func heading(_ level: Int) -> NSFont {
            let scale: [CGFloat] = [1.36, 1.24, 1.14, 1.06, 1.0, 1.0]
            return NSFont.monospacedSystemFont(ofSize: (size * scale[max(0, min(5, level - 1))]).rounded(), weight: .bold)
        }
    }

    // MARK: Rules

    struct Rule {
        let regex: NSRegularExpression
        let apply: (NSTextCheckingResult, NSTextStorage, Theme) -> Void

        init(_ pattern: String, _ options: NSRegularExpression.Options = [.anchorsMatchLines],
             _ apply: @escaping (NSTextCheckingResult, NSTextStorage, Theme) -> Void) {
            // These patterns are fixed and tested; a typo should fail loudly while building.
            regex = try! NSRegularExpression(pattern: pattern, options: options)
            self.apply = apply
        }
    }

    enum Rules {
        static func trait(_ trait: NSFontTraitMask, _ range: NSRange, _ ts: NSTextStorage) {
            ts.enumerateAttribute(.font, in: range) { value, sub, _ in
                guard let font = value as? NSFont else { return }
                ts.addAttribute(.font, value: NSFontManager.shared.convert(font, toHaveTrait: trait), range: sub)
            }
        }
        static func dim(_ r: NSRange, _ ts: NSTextStorage, _ t: Theme) {
            if r.location != NSNotFound, r.length > 0 { ts.addAttribute(.foregroundColor, value: t.syntax, range: r) }
        }

        static let all: [Rule] = [
            // # Heading
            Rule(#"^ {0,3}(#{1,6})(?=[ \t]|$)[^\n]*"#) { m, ts, t in
                ts.addAttribute(.font, value: t.heading(m.range(at: 1).length), range: m.range)
                dim(m.range(at: 1), ts, t)
            },
            // === or --- under a line, and --- rules
            Rule(#"^ {0,3}(?:=+|-{3,}|\*{3,}|_{3,})[ \t]*$"#) { m, ts, t in dim(m.range, ts, t) },
            // > quote
            Rule(#"^ {0,3}((?:>[ \t]?)+)[^\n]*"#) { m, ts, t in
                ts.addAttribute(.foregroundColor, value: t.quote, range: m.range)
                ts.addAttribute(.foregroundColor, value: t.accent, range: m.range(at: 1))
            },
            // list markers and task boxes
            Rule(#"^[ \t]*([-*+]|\d{1,9}[.)])[ \t]+(\[[ xX]\](?=[ \t]|$))?"#) { m, ts, t in
                ts.addAttribute(.foregroundColor, value: t.accent, range: m.range(at: 1))
                let box = m.range(at: 2)
                if box.location != NSNotFound {
                    ts.addAttribute(.foregroundColor, value: t.accent, range: box)
                    let mark = (ts.string as NSString).substring(with: NSRange(location: box.location + 1, length: 1))
                    if mark != " " {
                        let lineEnd = (ts.string as NSString).lineRange(for: box)
                        let rest = NSRange(location: NSMaxRange(box), length: max(0, NSMaxRange(lineEnd) - NSMaxRange(box)))
                        ts.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: rest)
                    }
                }
            },
            // table pipes
            Rule(#"^[ \t]*\|[^\n]*"#) { m, ts, t in
                let s = ts.string as NSString
                let row = s.substring(with: m.range)
                if row.allSatisfy({ "|-: \t".contains($0) }) { dim(m.range, ts, t); return }
                var i = m.range.location
                while i < NSMaxRange(m.range) {
                    if s.character(at: i) == 124 {
                        ts.addAttribute(.foregroundColor, value: t.syntax, range: NSRange(location: i, length: 1))
                    }
                    i += 1
                }
            },
            // **bold** and __bold__
            Rule(#"(\*\*|__)(?=\S)(.+?)(?<=\S)\1"#) { m, ts, t in
                trait(.boldFontMask, m.range(at: 2), ts)
                dim(NSRange(location: m.range.location, length: 2), ts, t)
                dim(NSRange(location: NSMaxRange(m.range) - 2, length: 2), ts, t)
            },
            // *italic* and _italic_
            Rule(#"(?<![*_\w])([*_])(?=[^\s*_])(.+?)(?<=[^\s*_])\1(?![*_\w])"#) { m, ts, t in
                trait(.italicFontMask, m.range(at: 2), ts)
                dim(m.range(at: 1), ts, t)
                dim(NSRange(location: NSMaxRange(m.range) - 1, length: 1), ts, t)
            },
            // ~~struck~~
            Rule(#"~~(?=\S)(.+?)(?<=\S)~~"#) { m, ts, t in
                ts.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: m.range(at: 1))
                ts.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range(at: 1))
                dim(NSRange(location: m.range.location, length: 2), ts, t)
                dim(NSRange(location: NSMaxRange(m.range) - 2, length: 2), ts, t)
            },
            // ==highlighted==
            Rule(#"==(?=\S)(.+?)(?<=\S)=="#) { m, ts, t in
                ts.addAttribute(.backgroundColor, value: t.mark, range: m.range(at: 1))
                dim(NSRange(location: m.range.location, length: 2), ts, t)
                dim(NSRange(location: NSMaxRange(m.range) - 2, length: 2), ts, t)
            },
            // [links](url) and ![pictures](url)
            Rule(#"(!?\[)([^\]\n]*)(\]\()([^)\n]*)(\))"#) { m, ts, t in
                dim(m.range(at: 1), ts, t); dim(m.range(at: 3), ts, t); dim(m.range(at: 5), ts, t)
                ts.addAttribute(.foregroundColor, value: t.link, range: m.range(at: 2))
                ts.addAttributes([.foregroundColor: NSColor.secondaryLabelColor, MarkdownHighlighter.noSpell: true],
                                 range: m.range(at: 4))
            },
            // [link][ref], [ref]: url, footnotes [^1]
            Rule(#"^ {0,3}\[[^\]\n]+\]:[ \t]+\S+[^\n]*"#) { m, ts, t in
                ts.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: m.range)
            },
            Rule(#"\[\^[^\]\n]+\]"#) { m, ts, t in ts.addAttribute(.foregroundColor, value: t.accent, range: m.range) },
            // bare web addresses and <autolinks>
            Rule(#"<?https?://[^\s<>()\]]+>?"#, []) { m, ts, t in
                ts.addAttributes([.foregroundColor: t.link, MarkdownHighlighter.noSpell: true], range: m.range)
            },
            // <html tags> and <!-- comments -->
            Rule(#"</?[A-Za-z][^>\n]*>|<!--.*?-->"#, []) { m, ts, t in
                dim(m.range, ts, t)
                ts.addAttribute(MarkdownHighlighter.noSpell, value: true, range: m.range)
            },
            // `inline code` (last, so nothing inside it is styled)
            Rule(#"(`+)(?!`)(.+?)(?<!`)\1(?!`)"#, []) { m, ts, t in
                ts.addAttributes([.font: t.font, .foregroundColor: t.inlineCode, MarkdownHighlighter.noSpell: true],
                                 range: m.range(at: 2))
                ts.removeAttribute(.strikethroughStyle, range: m.range(at: 2))
                dim(m.range(at: 1), ts, t)
                dim(NSRange(location: NSMaxRange(m.range) - m.range(at: 1).length, length: m.range(at: 1).length), ts, t)
            }
        ]
    }
}
