import AppKit
import WebKit

protocol PreviewDelegate: AnyObject {
    func previewDidRender(milliseconds: Double)
    func previewDidScroll(toLine line: Double)
    func previewOpenLink(_ href: String)
    func previewHover(_ href: String)
    func previewToggleTask(line: Int)
    func previewOpenDroppedFile(_ url: URL)
    func previewEditHere(line: Int)
    func previewFind(_ sender: Any?)
    func previewUserActed()
}

/// The web view, with the browser bits a reader doesn't want taken out of its menu.
final class TwofoldWebView: WKWebView {
    weak var owner: PreviewController?

    private static let unwanted: Set<String> = [
        "WKMenuItemIdentifierReload", "WKMenuItemIdentifierGoBack", "WKMenuItemIdentifierGoForward",
        "WKMenuItemIdentifierOpenLink", "WKMenuItemIdentifierOpenLinkInNewWindow",
        "WKMenuItemIdentifierDownloadLinkedFile", "WKMenuItemIdentifierOpenImageInNewWindow",
        "WKMenuItemIdentifierDownloadImage", "WKMenuItemIdentifierOpenFrameInNewWindow",
        "WKMenuItemIdentifierOpenMediaInNewWindow", "WKMenuItemIdentifierDownloadMedia"
    ]

    override func willOpenMenu(_ menu: NSMenu, with event: NSEvent) {
        menu.items.removeAll { item in item.identifier.map { Self.unwanted.contains($0.rawValue) } ?? false }
        while menu.items.first?.isSeparatorItem == true { menu.removeItem(at: 0) }
        if let line = owner?.contextLine, line >= 0 {
            let edit = NSMenuItem(title: "Edit Here", action: #selector(PreviewController.editHere(_:)), keyEquivalent: "")
            edit.target = owner
            edit.tag = line
            menu.insertItem(.separator(), at: 0)
            menu.insertItem(edit, at: 0)
        }
        while menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
        super.willOpenMenu(menu, with: event)
    }

    // Scrolling, clicking or typing here makes the reading view the side that leads.
    override func scrollWheel(with event: NSEvent) { owner?.delegate?.previewUserActed(); super.scrollWheel(with: event) }
    override func mouseDown(with event: NSEvent) { owner?.delegate?.previewUserActed(); super.mouseDown(with: event) }
    override func keyDown(with event: NSEvent) { owner?.delegate?.previewUserActed(); super.keyDown(with: event) }

    // Find commands (⌘F, ⌘G...) go to 2fold's own find bar.
    override func performTextFinderAction(_ sender: Any?) { owner?.delegate?.previewFind(sender) }
    @objc func performFindPanelAction(_ sender: Any?) { owner?.delegate?.previewFind(sender) }

    override func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(performTextFinderAction(_:)) || item.action == #selector(performFindPanelAction(_:)) {
            return true
        }
        return super.validateUserInterfaceItem(item)
    }
}

/// Keeps the page's message channel from holding on to the controller forever.
private final class WeakMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(_ target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(c, didReceive: message)
    }
}

/// Drives the reading view: sends it the text and settings, and passes on what the reader does.
final class PreviewController: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    let webView: TwofoldWebView
    weak var delegate: PreviewDelegate?
    private(set) var ready = false
    private(set) var lastRenderMS: Double = 30
    private(set) var contextLine: Int?
    private var queued: [() -> Void] = []
    private var current: (text: String, base: String)?
    private var updating = false
    private var nextText: String?

    override init() {
        let config = WKWebViewConfiguration()
        config.setURLSchemeHandler(AppSchemeHandler(), forURLScheme: "twofold-app")
        config.setURLSchemeHandler(FileSchemeHandler(), forURLScheme: "twofold-file")
        config.preferences.isElementFullscreenEnabled = false
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        let controller = WKUserContentController()
        config.userContentController = controller
        webView = TwofoldWebView(frame: .zero, configuration: config)
        super.init()
        controller.add(WeakMessageProxy(self), name: "twofold")
        webView.owner = self
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsMagnification = false
        webView.allowsBackForwardNavigationGestures = false
        webView.setValue(false, forKey: "drawsBackground")
        if #available(macOS 13.3, *) { webView.isInspectable = UserDefaults.standard.bool(forKey: "developerTools") }
        webView.pageZoom = Prefs.previewZoom
        loadShell()
    }

    private func loadShell() {
        ready = false
        webView.load(URLRequest(url: URL(string: "twofold-app://app/index.html")!))
    }

    private func whenReady(_ work: @escaping () -> Void) {
        if ready { work() } else { queued.append(work) }
    }

    private func call(_ body: String, _ arguments: [String: Any] = [:], done: ((Any?) -> Void)? = nil) {
        webView.callAsyncJavaScript(body, arguments: arguments, in: nil, in: .page) { result in
            if case .success(let value) = result { done?(value) } else { done?(nil) }
        }
    }

    // MARK: What the app asks of the page

    func load(text: String, base: String, line: Double, fragment: String?) {
        current = (text, base)
        nextText = nil
        whenReady { [weak self] in
            self?.call("Twofold.load(text, base, line, fragment); return true",
                       ["text": text, "base": base, "line": line, "fragment": fragment ?? ""])
        }
    }

    /// New text, keeping the reader's place. Updates never pile up: while one is being
    /// drawn, only the latest text waits.
    func update(text: String) {
        guard let current else { return }
        self.current = (text, current.base)
        guard ready else { return }
        if updating { nextText = text; return }
        updating = true
        call("return Twofold.update(text)", ["text": text]) { [weak self] _ in
            guard let self else { return }
            self.updating = false
            if let next = self.nextText { self.nextText = nil; self.update(text: next) }
        }
    }

    func setOptions(_ options: [String: Any]) {
        whenReady { [weak self] in self?.call("Twofold.setOptions(o); return true", ["o": options]) }
    }

    func scrollTo(line: Double, smooth: Bool = false) {
        whenReady { [weak self] in self?.call("Twofold.scrollToLine(line, smooth); return true", ["line": line, "smooth": smooth]) }
    }

    func scrollTo(fragment: String) {
        whenReady { [weak self] in self?.call("return Twofold.scrollToFragment(f)", ["f": fragment]) }
    }

    func topLine(_ done: @escaping (Double) -> Void) {
        guard ready else { return done(0) }
        call("return Twofold.topLine()") { done(($0 as? Double) ?? 0) }
    }

    func find(_ query: String, caseSensitive: Bool, done: @escaping (Int, Int) -> Void) {
        call("return Twofold.find(q, cs)", ["q": query, "cs": caseSensitive]) { value in
            let d = value as? [String: Any]
            done(d?["count"] as? Int ?? 0, d?["index"] as? Int ?? -1)
        }
    }

    func findStep(_ direction: Int, done: @escaping (Int, Int) -> Void) {
        call("return Twofold.findStep(d)", ["d": direction]) { value in
            let d = value as? [String: Any]
            done(d?["count"] as? Int ?? 0, d?["index"] as? Int ?? -1)
        }
    }

    func findClear() { call("Twofold.findClear(); return true") }

    func selectionText(_ done: @escaping (String) -> Void) {
        call("return Twofold.selectionText()") { done(($0 as? String) ?? "") }
    }

    func applyZoom() { webView.pageZoom = Prefs.previewZoom }

    // MARK: Printing

    func prepareForPrint(_ done: @escaping () -> Void) {
        guard ready else { return done() }
        call("await Twofold.prepareForPrint(); return true") { _ in done() }
    }

    func printOperation(with info: NSPrintInfo) -> NSPrintOperation {
        let operation = webView.printOperation(with: info)
        operation.view?.frame = webView.bounds
        return operation
    }

    // MARK: Messages from the page

    func userContentController(_ c: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            ready = true
            call("Twofold.setOptions(o); return true", ["o": Prefs.webOptions])
            if queued.isEmpty, let current {
                // The page restarted (it can, rarely): put the text back.
                call("Twofold.load(text, base, 0, ''); return true", ["text": current.text, "base": current.base])
            }
            let work = queued
            queued.removeAll()
            work.forEach { $0() }
        case "rendered":
            lastRenderMS = (body["ms"] as? Double) ?? lastRenderMS
            delegate?.previewDidRender(milliseconds: lastRenderMS)
        case "scroll":
            delegate?.previewDidScroll(toLine: (body["line"] as? Double) ?? 0)
        case "link":
            if let href = body["href"] as? String { delegate?.previewOpenLink(href) }
        case "hover":
            delegate?.previewHover((body["href"] as? String) ?? "")
        case "toggleTask":
            if let line = body["line"] as? Int { delegate?.previewToggleTask(line: line) }
        case "copy":
            if let text = body["text"] as? String {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(text, forType: .string)
            }
        case "contextLine":
            contextLine = body["line"] as? Int
        default:
            break
        }
    }

    @objc func editHere(_ sender: NSMenuItem) {
        delegate?.previewEditHere(line: sender.tag)
    }

    // MARK: Navigation: the page never goes anywhere

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { return decisionHandler(.cancel) }
        if url.scheme == "twofold-app" && (url.path == "/index.html" || url.path.isEmpty) {
            return decisionHandler(.allow)
        }
        decisionHandler(.cancel)
        if url.isFileURL {
            delegate?.previewOpenDroppedFile(url)  // a file dropped onto the page
        } else if action.navigationType == .linkActivated {
            delegate?.previewOpenLink(url.absoluteString)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        loadShell()
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { delegate?.previewOpenLink(url.absoluteString) }
        return nil
    }
}
