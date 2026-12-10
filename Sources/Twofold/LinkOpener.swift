import AppKit

/// What happens when a link in a document is clicked.
///  - Web and mail links open in the browser / Mail.
///  - Other Markdown files open in 2fold (in a new tab), at the #heading if one is given.
///  - Documents and pictures open in their usual app.
///  - Anything else (programs, scripts, installers) is only shown in Finder, never run.
enum LinkOpener {
    static let markdownExtensions: Set<String> = ["md", "markdown", "mdown", "mkd", "mkdn", "mdwn", "mdtxt", "mdtext"]
    static let openableExtensions: Set<String> = [
        "pdf", "png", "jpg", "jpeg", "gif", "webp", "heic", "tif", "tiff", "bmp", "svg",
        "txt", "csv", "tsv", "json", "log", "rtf", "html", "htm",
        "docx", "doc", "xlsx", "xls", "pptx", "ppt", "pages", "numbers", "key",
        "mp4", "mov", "m4v", "mp3", "m4a", "wav", "stl", "3mf", "step", "stp"
    ]

    static func open(_ href: String, from document: URL?) {
        let link = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty else { return }

        if let url = URL(string: link), let scheme = url.scheme?.lowercased(), scheme.count > 1 {
            switch scheme {
            case "http", "https", "mailto", "tel", "ftp":
                NSWorkspace.shared.open(url)
            case "file":
                openLocal(URL(fileURLWithPath: url.path), fragment: url.fragment)
            case "twofold-file":
                openLocal(URL(fileURLWithPath: url.path), fragment: url.fragment)
            default:
                NSSound.beep()  // javascript:, data: and unknown kinds are never followed
            }
            return
        }

        var path = link
        var fragment: String?
        if let hash = path.firstIndex(of: "#") {
            fragment = String(path[path.index(after: hash)...])
            path = String(path[..<hash])
        }
        if let query = path.firstIndex(of: "?") { path = String(path[..<query]) }
        path = path.removingPercentEncoding ?? path
        if path.hasPrefix("<") && path.hasSuffix(">") { path = String(path.dropFirst().dropLast()) }

        let target: URL
        if path.hasPrefix("/") {
            target = URL(fileURLWithPath: path)
        } else if path.hasPrefix("~") {
            target = URL(fileURLWithPath: (path as NSString).expandingTildeInPath)
        } else if let folder = document?.deletingLastPathComponent() {
            target = folder.appendingPathComponent(path).standardizedFileURL
        } else {
            NSSound.beep()
            return
        }
        openLocal(target, fragment: fragment)
    }

    static func openLocal(_ url: URL, fragment: String?) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder) else {
            let alert = NSAlert()
            alert.messageText = "2fold can’t find “\(url.lastPathComponent)”."
            alert.informativeText = "The link points to \(url.path), which doesn’t exist."
            alert.runModal()
            return
        }
        if isFolder.boolValue {
            NSWorkspace.shared.activateFileViewerSelecting([url])
            return
        }
        let ext = url.pathExtension.lowercased()
        if markdownExtensions.contains(ext) {
            NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { document, _, _ in
                if let document = document as? MarkdownDocument, let fragment, !fragment.isEmpty {
                    document.jump(toFragment: fragment)
                }
            }
        } else if openableExtensions.contains(ext) {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.activateFileViewerSelecting([url])
        }
    }
}
