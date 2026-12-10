import Foundation
import WebKit

private func mimeType(forExtension ext: String) -> String {
    switch ext.lowercased() {
    case "html", "htm": return "text/html; charset=utf-8"
    case "js": return "text/javascript; charset=utf-8"
    case "css": return "text/css; charset=utf-8"
    case "json": return "application/json"
    case "woff2": return "font/woff2"
    case "woff": return "font/woff"
    case "ttf": return "font/ttf"
    case "svg": return "image/svg+xml"
    case "png": return "image/png"
    case "jpg", "jpeg": return "image/jpeg"
    case "gif": return "image/gif"
    case "webp": return "image/webp"
    case "avif": return "image/avif"
    case "heic": return "image/heic"
    case "bmp": return "image/bmp"
    case "ico": return "image/x-icon"
    case "tif", "tiff": return "image/tiff"
    case "mp4", "m4v": return "video/mp4"
    case "mov": return "video/quicktime"
    case "webm": return "video/webm"
    case "mp3": return "audio/mpeg"
    case "m4a": return "audio/mp4"
    case "wav": return "audio/wav"
    default: return "application/octet-stream"
    }
}

private func respond(_ task: WKURLSchemeTask, url: URL, data: Data, type: String) {
    let headers = ["Content-Type": type, "Content-Length": String(data.count), "Cache-Control": "no-cache"]
    let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: headers)!
    task.didReceive(response)
    task.didReceive(data)
    task.didFinish()
}

/// twofold-app://app/... : 2fold's own page, scripts, styles and fonts, from inside the app.
final class AppSchemeHandler: NSObject, WKURLSchemeHandler {
    private let root = Bundle.main.resourceURL!.appendingPathComponent("Web", isDirectory: true).standardizedFileURL

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let path = url.path.isEmpty || url.path == "/" ? "index.html" : String(url.path.dropFirst())
        let file = root.appendingPathComponent(path).standardizedFileURL
        guard file.path.hasPrefix(root.path + "/"), let data = try? Data(contentsOf: file) else {
            return task.didFailWithError(URLError(.fileDoesNotExist))
        }
        respond(task, url: url, data: data, type: mimeType(forExtension: file.pathExtension))
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

/// twofold-file://local/<path> : pictures and media a Markdown file points at. Only picture,
/// video and sound files are handed over; nothing else on the disk can be read this way.
final class FileSchemeHandler: NSObject, WKURLSchemeHandler {
    static let allowed: Set<String> = ["png", "jpg", "jpeg", "gif", "webp", "avif", "heic", "bmp", "ico", "tif",
                                       "tiff", "svg", "mp4", "m4v", "mov", "webm", "mp3", "m4a", "wav"]
    private var running = Set<ObjectIdentifier>()

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url else { return task.didFailWithError(URLError(.badURL)) }
        let path = url.path
        let ext = (path as NSString).pathExtension.lowercased()
        guard Self.allowed.contains(ext) else { return task.didFailWithError(URLError(.noPermissionsToReadFile)) }
        let id = ObjectIdentifier(task as AnyObject)
        running.insert(id)
        DispatchQueue.global(qos: .userInitiated).async {
            let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe)
            DispatchQueue.main.async {
                guard self.running.remove(id) != nil else { return }
                if let data {
                    respond(task, url: url, data: data, type: mimeType(forExtension: ext))
                } else {
                    task.didFailWithError(URLError(.fileDoesNotExist))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        running.remove(ObjectIdentifier(task as AnyObject))
    }
}

/// The address of a folder as the reading view sees it (for pictures next to the file).
func twofoldFileBase(for documentURL: URL?) -> String {
    guard let folder = documentURL?.deletingLastPathComponent() else { return "" }
    var path = folder.path
    if !path.hasSuffix("/") { path += "/" }
    var components = URLComponents()
    components.scheme = "twofold-file"
    components.host = "local"
    components.path = path
    return components.url?.absoluteString ?? ""
}
