import SwiftUI
import UniformTypeIdentifiers

/// Shown when 2fold starts without a file: open, start a new one, or pick a recent one.
struct WelcomeView: View {
    let recent: [URL]
    let open: () -> Void
    let new: () -> Void
    let tour: () -> Void
    let openURL: (URL) -> Void
    @State private var dropTarget = false

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 12) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 104, height: 104)
                Wordmark(size: 36)
                Text("Read and write Markdown").foregroundStyle(.secondary)
                VStack(spacing: 8) {
                    Button(action: open) { Label("Open a File…", systemImage: "folder").frame(maxWidth: .infinity) }
                        .keyboardShortcut("o")
                    Button(action: new) { Label("New Document", systemImage: "square.and.pencil").frame(maxWidth: .infinity) }
                    Button(action: tour) { Label("Feature Tour", systemImage: "sparkles").frame(maxWidth: .infinity) }
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .frame(width: 210)
                .padding(.top, 8)
                Text("or drop a Markdown file on this window")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .padding(.top, 4)
            }
            .padding(32)
            .frame(width: 330)

            Divider()

            VStack(alignment: .leading, spacing: 6) {
                Text("Recent Files").font(.headline).padding(.horizontal, 14).padding(.top, 18)
                if recent.isEmpty {
                    Text("Files you open will be listed here.")
                        .foregroundStyle(.secondary)
                        .padding(14)
                    Spacer()
                } else {
                    List(recent, id: \.self) { url in
                        Button { openURL(url) } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent).lineLimit(1)
                                Text((url.deletingLastPathComponent().path as NSString).abbreviatingWithTildeInPath)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                    .listStyle(.sidebar)
                }
            }
            .frame(width: 330)
        }
        .frame(height: 400)
        .overlay {
            if dropTarget {
                RoundedRectangle(cornerRadius: 14).stroke(Color.accentColor, lineWidth: 3).padding(6)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTarget) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { DispatchQueue.main.async { openURL(url) } }
                }
            }
            return true
        }
    }
}

/// 2fold ▸ Settings.
struct SettingsView: View {
    @ObservedObject var updater: Updater
    let openUpdate: @MainActor () -> Void
    @AppStorage(Prefs.Key.appearance) private var appearance = "system"
    @AppStorage(Prefs.Key.readingFont) private var readingFont = "sans"
    @AppStorage(Prefs.Key.pageWidth) private var pageWidth = "readable"
    @AppStorage(Prefs.Key.inlineMath) private var inlineMath = "auto"
    @AppStorage(Prefs.Key.keepLineBreaks) private var keepLineBreaks = false
    @AppStorage(Prefs.Key.editorFontSize) private var editorFontSize = 13.0
    @AppStorage(Prefs.Key.spellCheck) private var spellCheck = true
    @AppStorage(Prefs.Key.checkForUpdates) private var checkForUpdates = true

    init(updater: Updater, openUpdate: @escaping @MainActor () -> Void) {
        self.updater = updater
        self.openUpdate = openUpdate
    }

    var body: some View {
        Form {
            Section("Reading") {
                Picker("Appearance", selection: $appearance) {
                    Text("Match System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                Picker("Font", selection: $readingFont) {
                    Text("Sans Serif").tag("sans")
                    Text("Serif").tag("serif")
                }
                Picker("Page width", selection: $pageWidth) {
                    Text("Readable").tag("readable")
                    Text("Wide").tag("wide")
                    Text("Full window").tag("full")
                }
                Picker("Maths between $ signs", selection: $inlineMath) {
                    Text("When the file has maths").tag("auto")
                    Text("Always").tag("on")
                    Text("Never").tag("off")
                }
                Toggle("Keep single line breaks", isOn: $keepLineBreaks)
            }
            Section("Editing") {
                Stepper("Text size: \(Int(editorFontSize)) pt", value: $editorFontSize, in: 9...32, step: 1)
                Toggle("Check spelling while typing", isOn: $spellCheck)
            }
            Section("Software update") {
                Toggle("Check for new versions automatically", isOn: $checkForUpdates)
                UpdateStatusRow(updater: updater, openUpdate: openUpdate)
                Text("To look for new versions, 2fold downloads one small file from its GitHub page. Nothing about you or your documents is sent.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize()
    }
}
