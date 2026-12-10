import Foundation

/// One heading in a Markdown file, for the contents sidebar.
public struct Heading: Equatable, Sendable {
    public var level: Int
    public var text: String
    /// Zero-based line number in the file.
    public var line: Int

    public init(level: Int, text: String, line: Int) {
        self.level = level
        self.text = text
        self.line = line
    }
}

public enum MarkdownOutline {
    /// The headings of a Markdown file, skipping code blocks and the "---" settings block.
    public static func headings(in text: String) -> [Heading] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        var result: [Heading] = []
        var i = frontMatterEnd(lines)
        var openFence: (char: Character, count: Int)?
        var previousIsParagraph = false

        while i < lines.count {
            let line = lines[i]
            defer { i += 1 }

            if let fence = fence(line) {
                if let open = openFence {
                    if fence.char == open.char && fence.count >= open.count && !fence.hasInfo { openFence = nil }
                } else {
                    openFence = (fence.char, fence.count)
                }
                previousIsParagraph = false
                continue
            }
            if openFence != nil { continue }

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty { previousIsParagraph = false; continue }
            if indent(line) >= 4 && !previousIsParagraph { continue }

            var body = Substring(trimmed)
            while body.hasPrefix(">") { body = body.dropFirst().drop(while: { $0 == " " || $0 == "\t" }) }

            if let h = atx(body) {
                result.append(Heading(level: h.level, text: plain(h.text), line: i))
                previousIsParagraph = false
                continue
            }
            // A line of === or --- under a paragraph line turns that line into a heading.
            if previousIsParagraph, indent(line) < 4, let level = setextLevel(trimmed) {
                let title = lines[i - 1].trimmingCharacters(in: .whitespaces)
                result.append(Heading(level: level, text: plain(title), line: i - 1))
                previousIsParagraph = false
                continue
            }
            previousIsParagraph = startsParagraph(trimmed)
        }
        return result
    }

    static func frontMatterEnd(_ lines: [Substring]) -> Int {
        guard let first = lines.first, first.trimmingCharacters(in: .whitespaces) == "---", lines.count > 2 else { return 0 }
        let next = lines[1].trimmingCharacters(in: .whitespaces)
        guard next.range(of: #"^["']?[A-Za-z0-9_][^:]*["']?:(\s|$)"#, options: .regularExpression) != nil else { return 0 }
        for j in 1..<min(lines.count, 400) {
            let t = lines[j].trimmingCharacters(in: .whitespaces)
            if t == "---" || t == "..." { return j + 1 }
        }
        return 0
    }

    static func indent(_ s: Substring) -> Int {
        var n = 0
        for c in s {
            if c == " " { n += 1 } else if c == "\t" { n += 4 } else { break }
        }
        return n
    }

    static func fence(_ s: Substring) -> (char: Character, count: Int, hasInfo: Bool)? {
        guard indent(s) <= 3 else { return nil }
        let t = s.drop(while: { $0 == " " })
        guard let c = t.first, c == "`" || c == "~" else { return nil }
        let count = t.prefix(while: { $0 == c }).count
        guard count >= 3 else { return nil }
        let rest = t.dropFirst(count).trimmingCharacters(in: .whitespaces)
        if c == "`" && rest.contains("`") { return nil }
        return (c, count, !rest.isEmpty)
    }

    static func atx(_ s: Substring) -> (level: Int, text: String)? {
        let hashes = s.prefix(while: { $0 == "#" }).count
        guard (1...6).contains(hashes) else { return nil }
        let rest = s.dropFirst(hashes)
        guard rest.isEmpty || rest.first == " " || rest.first == "\t" else { return nil }
        var text = rest.trimmingCharacters(in: .whitespaces)
        // A closing run of #s is decoration, not text.
        if let r = text.range(of: #"(^|\s)#+\s*$"#, options: .regularExpression) {
            text = String(text[..<r.lowerBound]).trimmingCharacters(in: .whitespaces)
        }
        return (hashes, text)
    }

    static func setextLevel(_ t: String) -> Int? {
        if t.allSatisfy({ $0 == "=" }) { return 1 }
        if t.allSatisfy({ $0 == "-" }) { return 2 }
        return nil
    }

    static func startsParagraph(_ t: String) -> Bool {
        guard let c = t.first else { return false }
        if "#>|".contains(c) { return false }
        if t.range(of: #"^([-*+]|\d{1,9}[.)])(\s|$)"#, options: .regularExpression) != nil { return false }
        if t.range(of: #"^([-*_])(\s*\1){2,}\s*$"#, options: .regularExpression) != nil { return false }
        if t.hasPrefix("<") { return false }
        return true
    }

    /// Heading text without Markdown marks: "**Setup** and `build`" -> "Setup and build".
    public static func plain(_ s: String) -> String {
        var t = s
        t = t.replacingOccurrences(of: #"!?\[([^\]]*)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"!?\[([^\]]*)\]\[[^\]]*\]"#, with: "$1", options: .regularExpression)
        t = t.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(\*\*|__|~~|==)"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: #"(?<![\w*])[*_](?=\S)|(?<=\S)[*_](?![\w*])"#, with: "", options: .regularExpression)
        t = t.replacingOccurrences(of: "`", with: "")
        return t.trimmingCharacters(in: .whitespaces)
    }
}

/// Where each line starts, so a character position and a line number can be swapped quickly.
public struct LineIndex: Sendable {
    public private(set) var starts: [Int] = [0]
    public private(set) var length: Int = 0

    public init(_ string: NSString) {
        length = string.length
        var starts = [0]
        starts.reserveCapacity(length / 40 + 1)
        let chunk = 65_536
        var buffer = [unichar](repeating: 0, count: chunk)
        var location = 0
        while location < length {
            let n = min(chunk, length - location)
            string.getCharacters(&buffer, range: NSRange(location: location, length: n))
            for k in 0..<n where buffer[k] == 10 { starts.append(location + k + 1) }
            location += n
        }
        self.starts = starts
    }

    public var count: Int { starts.count }

    public func line(at offset: Int) -> Int {
        var lo = 0, hi = starts.count - 1, best = 0
        while lo <= hi {
            let mid = (lo + hi) / 2
            if starts[mid] <= offset { best = mid; lo = mid + 1 } else { hi = mid - 1 }
        }
        return best
    }

    public func offset(ofLine line: Int) -> Int {
        if line <= 0 { return 0 }
        if line >= starts.count { return length }
        return starts[line]
    }
}

/// Word count that works in any script: runs of characters that are not spaces or punctuation.
public enum WordCount {
    public static func count(_ string: NSString) -> Int {
        let length = string.length
        let chunk = 65_536
        var buffer = [unichar](repeating: 0, count: chunk)
        var words = 0
        var inWord = false
        var location = 0
        while location < length {
            let n = min(chunk, length - location)
            string.getCharacters(&buffer, range: NSRange(location: location, length: n))
            for k in 0..<n {
                let c = buffer[k]
                let separator: Bool
                switch c {
                case 0x20, 0x09, 0x0A, 0x0D, 0xA0: separator = true
                case 0x21...0x2F where c != 0x27 && c != 0x2D: separator = true
                case 0x3A...0x40, 0x5B...0x60, 0x7B...0x7E: separator = true
                case 0x2000...0x2018, 0x201A...0x206F, 0x3000...0x303F: separator = true
                default: separator = false
                }
                if separator { inWord = false }
                else if !inWord {
                    if c != 0x27 && c != 0x2D { words += 1; inWord = true }
                }
            }
            location += n
        }
        return words
    }
}
