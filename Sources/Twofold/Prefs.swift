import AppKit

/// 2fold's settings, kept in UserDefaults. Any change is announced with `Prefs.changed`
/// so every open window can follow at once.
enum Prefs {
    static let changed = Notification.Name("TwofoldPrefsChanged")
    private static let d = UserDefaults.standard

    enum Key {
        static let appearance = "appearance"          // system | light | dark
        static let readingFont = "readingFont"        // sans | serif
        static let pageWidth = "pageWidth"            // readable | wide | full
        static let inlineMath = "inlineMath"          // auto | on | off
        static let keepLineBreaks = "keepLineBreaks"
        static let previewZoom = "previewZoom"
        static let editorFontSize = "editorFontSize"
        static let showSidebar = "showSidebar"
        static let sidebarMode = "sidebarMode"        // contents | files
        static let spellCheck = "spellCheck"
        static let checkForUpdates = "checkForUpdates"     // Bool: look for new versions (on unless switched off)
        static let lastUpdateCheck = "lastUpdateCheck"     // Date of the last check that worked
        static let updateWindowShown = "updateWindowShown" // the version whose window opened by itself
        static let updateAttempt = "updateAttempt"         // the version 2fold quit to install
    }

    static let ourKeys = [Key.appearance, Key.readingFont, Key.pageWidth, Key.inlineMath, Key.keepLineBreaks,
                          Key.previewZoom, Key.editorFontSize, Key.spellCheck]

    static func registerDefaults() {
        d.register(defaults: [
            Key.appearance: "system",
            Key.readingFont: "sans",
            Key.pageWidth: "readable",
            Key.inlineMath: "auto",
            Key.keepLineBreaks: false,
            Key.previewZoom: 1.0,
            Key.editorFontSize: 13.0,
            Key.showSidebar: true,
            Key.sidebarMode: "contents",
            Key.spellCheck: true,
            Key.checkForUpdates: true
        ])
    }

    static var appearance: String { get { d.string(forKey: Key.appearance) ?? "system" } set { set(newValue, Key.appearance) } }
    static var readingFont: String { get { d.string(forKey: Key.readingFont) ?? "sans" } set { set(newValue, Key.readingFont) } }
    static var pageWidth: String { get { d.string(forKey: Key.pageWidth) ?? "readable" } set { set(newValue, Key.pageWidth) } }
    static var inlineMath: String { get { d.string(forKey: Key.inlineMath) ?? "auto" } set { set(newValue, Key.inlineMath) } }
    static var keepLineBreaks: Bool { get { d.bool(forKey: Key.keepLineBreaks) } set { set(newValue, Key.keepLineBreaks) } }
    static var spellCheck: Bool { get { d.bool(forKey: Key.spellCheck) } set { set(newValue, Key.spellCheck) } }
    static var checkForUpdates: Bool { d.bool(forKey: Key.checkForUpdates) }
    static var showSidebar: Bool { get { d.bool(forKey: Key.showSidebar) } set { d.set(newValue, forKey: Key.showSidebar) } }
    static var sidebarMode: String { get { d.string(forKey: Key.sidebarMode) ?? "contents" } set { d.set(newValue, forKey: Key.sidebarMode) } }

    static var previewZoom: Double {
        get { min(3, max(0.5, d.double(forKey: Key.previewZoom))) }
        set { set(min(3, max(0.5, (newValue * 10).rounded() / 10)), Key.previewZoom) }
    }
    static var editorFontSize: Double {
        get { min(32, max(9, d.double(forKey: Key.editorFontSize))) }
        set { set(min(32, max(9, newValue.rounded())), Key.editorFontSize) }
    }

    /// Writing a setting is enough: the app delegate notices the change and tells every window.
    private static func set(_ value: Any, _ key: String) {
        d.set(value, forKey: key)
    }

    static func announce() {
        applyAppearance()
        NotificationCenter.default.post(name: changed, object: nil)
    }

    static func applyAppearance() {
        switch appearance {
        case "light": NSApp.appearance = NSAppearance(named: .aqua)
        case "dark": NSApp.appearance = NSAppearance(named: .darkAqua)
        default: NSApp.appearance = nil
        }
    }

    /// What the reading view needs to know.
    static var webOptions: [String: Any] {
        ["font": readingFont, "width": pageWidth, "inlineMath": inlineMath, "breaks": keepLineBreaks]
    }

    /// A snapshot of every setting, to tell whether a defaults change touched ours.
    static var snapshot: [String] { ourKeys.map { "\(d.object(forKey: $0) ?? "")" } }
}

enum ViewMode: String {
    case read, split, edit
}

/// Where the reader was in each file, so reopening a file goes back to the same place.
enum ReadingPositions {
    private static let key = "readingPositions"
    private static var pending: [String: Double] = [:]
    private static var flushScheduled = false

    static func line(for url: URL?) -> Double? {
        guard let url else { return nil }
        if let p = pending[url.path] { return p }
        let all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        return all[url.path]?.first
    }

    static func save(_ line: Double, for url: URL?) {
        guard let url else { return }
        pending[url.path] = line
        guard !flushScheduled else { return }
        flushScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { flush() }
    }

    static func flush() {
        flushScheduled = false
        guard !pending.isEmpty else { return }
        var all = UserDefaults.standard.dictionary(forKey: key) as? [String: [Double]] ?? [:]
        let now = Date().timeIntervalSince1970
        for (path, line) in pending { all[path] = [line, now] }
        pending.removeAll()
        if all.count > 400 {
            let keep = all.sorted { ($0.value.last ?? 0) > ($1.value.last ?? 0) }.prefix(300)
            all = Dictionary(uniqueKeysWithValues: keep.map { ($0.key, $0.value) })
        }
        UserDefaults.standard.set(all, forKey: key)
    }
}
