import Cocoa
import QuickLookUI
import JavaScriptCore
import UniformTypeIdentifiers
import os
import TwofoldCore

private let log = Logger(subsystem: "com.avaagentone.twofold.quicklook", category: "preview")

/// Finder's Space-bar preview for Markdown files. Finder shows previews without running
/// any page scripts, so 2fold's renderer runs here (in JavaScriptCore) and Finder gets a
/// finished page: same look as the app, code already coloured, maths already drawn.
@objc(TwofoldPreviewProvider)
final class PreviewProvider: QLPreviewProvider, QLPreviewingController {
    func providePreview(for request: QLFilePreviewRequest) async throws -> QLPreviewReply {
        let url = request.fileURL
        let started = Date()
        let page: Renderer.Page
        do {
            let data = try Data(contentsOf: url)
            let (text, _) = TextCoding.decode(data)
            page = try Renderer.shared.page(for: text, fileURL: url)
        } catch {
            log.error("2fold preview failed: \(String(describing: error), privacy: .public)")
            throw error
        }
        log.notice("2fold preview ready: \(page.html.utf8.count, privacy: .public) bytes, \(page.attachments.count, privacy: .public) pictures, \(Int(Date().timeIntervalSince(started) * 1000), privacy: .public) ms")
        // For checking the preview's look: `defaults write <container prefs> writeLastPreview -bool YES`
        // saves the last page into this extension's own temporary folder.
        if UserDefaults.standard.bool(forKey: "writeLastPreview") {
            let out = FileManager.default.temporaryDirectory.appendingPathComponent("last-preview.html")
            try? Data(page.html.utf8).write(to: out)
            log.notice("2fold preview saved to \(out.path, privacy: .public)")
        }
        let reply = QLPreviewReply(dataOfContentType: .html, contentSize: CGSize(width: 920, height: 1100)) { reply in
            reply.stringEncoding = .utf8
            reply.attachments = page.attachments
            return Data(page.html.utf8)
        }
        reply.title = url.lastPathComponent
        return reply
    }
}

enum PreviewError: Error { case renderer(String) }

final class Renderer {
    static let shared = Renderer()
    private let lock = NSLock()
    private var context: JSContext?
    private var baseCSS = ""
    private var mathCSS = ""
    private let web = Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true)

    private static let scripts = [
        "vendor/markdown-it.min.js", "vendor/markdown-it-footnote.min.js", "vendor/markdown-it-deflist.min.js",
        "vendor/markdown-it-mark.min.js", "vendor/markdown-it-sub.min.js", "vendor/markdown-it-sup.min.js",
        "vendor/markdown-it-emoji.min.js", "vendor/katex/katex.min.js", "vendor/hljs/highlight.min.js",
        "vendor/hljs/languages.min.js", "twofold-render.js"
    ]

    private func read(_ path: String) -> String {
        (try? String(contentsOf: web.appendingPathComponent(path), encoding: .utf8)) ?? ""
    }

    private func setUp() throws -> JSContext {
        if let context { return context }
        guard let ctx = JSContext() else { throw PreviewError.renderer("JavaScriptCore is not available") }
        var failure: String?
        ctx.exceptionHandler = { _, exception in failure = exception?.toString() }
        for script in Self.scripts {
            ctx.evaluateScript(read(script), withSourceURL: URL(string: "twofold://\(script)"))
            if let failure { throw PreviewError.renderer("\(script): \(failure)") }
        }

        let light = read("vendor/hljs/styles/github.min.css")
        let dark = read("vendor/hljs/styles/github-dark.min.css")
        baseCSS = read("twofold.css")
            + "\n@media print, (prefers-color-scheme: light) {\n\(light)\n}\n@media screen and (prefers-color-scheme: dark) {\n\(dark)\n}\n"
            + """
            .twofold-mermaid::before { content: "Diagram: open the file in 2fold to see it drawn"; display: block;
              font: 11px var(--sans); color: var(--faint); text-align: start; margin-bottom: 4px; }
            .twofold-preview-note { font: 12px var(--sans); color: var(--faint); border-top: 1px solid var(--hairline);
              padding-top: 10px; margin-top: 28px; }
            """

        // KaTeX's fonts travel inside the page, since a preview can't load files on its own.
        var katex = read("vendor/katex/katex.min.css")
        if let regex = try? NSRegularExpression(pattern: #"url\(fonts/([A-Za-z0-9_-]+)\.woff2\) format\("woff2"\)(,url\([^)]*\) format\("[a-z]+"\))*"#) {
            let ns = katex as NSString
            var out = ""
            var last = 0
            for m in regex.matches(in: katex, range: NSRange(location: 0, length: ns.length)) {
                out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                let name = ns.substring(with: m.range(at: 1))
                if let font = try? Data(contentsOf: web.appendingPathComponent("vendor/katex/fonts/\(name).woff2")) {
                    out += "url(data:font/woff2;base64,\(font.base64EncodedString())) format(\"woff2\")"
                }
                last = NSMaxRange(m.range)
            }
            out += ns.substring(from: last)
            katex = out
        }
        mathCSS = katex
        context = ctx
        return ctx
    }

    struct Page {
        var html: String
        var attachments: [String: QLPreviewReplyAttachment]
    }

    func page(for fullText: String, fileURL: URL) throws -> Page {
        lock.lock()
        defer { lock.unlock() }
        let ctx = try setUp()

        var text = fullText
        var note = ""
        let limit = 1_200_000
        if (text as NSString).length > limit {
            text = (text as NSString).substring(to: limit)
            note = "<p class=\"twofold-preview-note\">The preview shows the first part of this long file. Open it in 2fold to see everything.</p>"
        }
        let big = (text as NSString).length > 300_000
        guard let render = ctx.objectForKeyedSubscript("TwofoldRender")?.objectForKeyedSubscript("render"),
              let result = render.call(withArguments: [text, ["highlightNow": !big, "inlineMath": "auto"]]),
              let body = result.objectForKeyedSubscript("html")?.toString()
        else { throw PreviewError.renderer("render failed") }
        let hasMath = result.objectForKeyedSubscript("hasMath")?.toBool() ?? false

        let (html, attachments) = attachPictures(in: body, folder: fileURL.deletingLastPathComponent())
        let title = fileURL.lastPathComponent.replacingOccurrences(of: "<", with: "&lt;")
        let page = """
        <!DOCTYPE html>
        <html lang="en"><head><meta charset="utf-8"><meta name="color-scheme" content="light dark">
        <title>\(title)</title><style>\(baseCSS)\n\(hasMath ? mathCSS : "")</style></head>
        <body><main id="content">\(html)\(note)</main></body></html>
        """
        return Page(html: page, attachments: attachments)
    }

    /// Pictures next to the file are packed into the preview when the preview is allowed
    /// to read them; any it can't read show their description instead.
    private func attachPictures(in html: String, folder: URL) -> (String, [String: QLPreviewReplyAttachment]) {
        guard let regex = try? NSRegularExpression(pattern: #"<img\b([^>]*?)\bsrc="([^"]+)"([^>]*)>"#) else { return (html, [:]) }
        // <picture> alternatives (a dark-mode logo, say) can't be packed in; the <img> inside
        // the <picture> is the version every reader understands, so keep only that.
        let html = html.replacingOccurrences(of: #"<source\b[^>]*>"#, with: "", options: .regularExpression)
        let ns = html as NSString
        var out = ""
        var last = 0
        var attachments: [String: QLPreviewReplyAttachment] = [:]
        var total = 0
        for m in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            last = NSMaxRange(m.range)
            let src = ns.substring(with: m.range(at: 2))
            if src.hasPrefix("http://") || src.hasPrefix("https://") || src.hasPrefix("data:") {
                out += ns.substring(with: m.range)
                continue
            }
            let path = (src.removingPercentEncoding ?? src).replacingOccurrences(of: "&amp;", with: "&")
            let file = path.hasPrefix("/") ? URL(fileURLWithPath: path) : folder.appendingPathComponent(path).standardizedFileURL
            let type = UTType(filenameExtension: file.pathExtension) ?? .image
            if total < 25_000_000, type.conforms(to: .image), let data = try? Data(contentsOf: file) {
                total += data.count
                let id = "picture\(attachments.count + 1).\(file.pathExtension)"
                attachments[id] = QLPreviewReplyAttachment(data: data, contentType: type)
                out += "<img\(ns.substring(with: m.range(at: 1)))src=\"cid:\(id)\"\(ns.substring(with: m.range(at: 3)))>"
            } else {
                let alt = (ns.substring(with: m.range) as NSString).range(of: #"alt="[^"]*""#, options: .regularExpression)
                let altText = alt.location == NSNotFound ? "" : (ns.substring(with: m.range) as NSString).substring(with: alt).dropFirst(5).dropLast()
                out += "<span class=\"twofold-tex\">[picture\(altText.isEmpty ? "" : ": \(altText)")]</span>"
            }
        }
        out += ns.substring(from: last)
        return (out, attachments)
    }
}
