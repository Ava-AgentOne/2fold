import AppKit
import SwiftUI

/// The update window (Baro's, carried over). It opens by itself once for each new version
/// without taking the keyboard, and from 2fold ▸ Check for Updates… or Settings.
@MainActor
final class UpdateWindowController: NSObject, NSWindowDelegate {
    private var window: NSWindow?
    private let updater: Updater

    init(updater: Updater) {
        self.updater = updater
        super.init()
    }

    /// `activate` false: the window comes to the front, but the app in use keeps the keyboard.
    func show(activate: Bool) {
        if window == nil {
            let hosting = NSHostingController(rootView: UpdateView(updater: updater) { [weak self] in self?.close() })
            hosting.sizingOptions = [.preferredContentSize]
            let window = NSWindow(contentViewController: hosting)
            window.title = "2fold Update"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.delegate = self
            window.center()
            self.window = window
        }
        guard let window else { return }
        if activate {
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFrontRegardless()
        }
    }

    func close() {
        window?.close()
    }

    func windowWillClose(_ notification: Notification) {
        updater.windowClosed()
    }
}

/// What's new with Later / Install Now; the download; a check in progress; or what went wrong.
struct UpdateView: View {
    @ObservedObject var updater: Updater
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 15, weight: .semibold))
                    if !subtitle.isEmpty {
                        Text(subtitle)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            switch updater.installState {
            case .downloading(let received, let total):
                downloading(received: received, total: total)
            case .installing:
                installing
            case .failed(let message):
                failed(message)
            case .idle:
                if let release = updater.release {
                    ready(release)
                } else if updater.checkState == .checking {
                    checking
                } else if case .failed = updater.checkState {
                    checkFailed
                } else {
                    upToDate
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 18)
        .frame(width: 440, alignment: .leading)
    }

    private var title: String {
        let version = updater.release?.version ?? ""
        switch updater.installState {
        case .downloading, .installing: return "Updating 2fold to \(version)"
        case .failed: return "2fold couldn't update itself"
        case .idle:
            if updater.release != nil { return "2fold \(version) is ready" }
            switch updater.checkState {
            case .checking: return "Looking for a new version…"
            case .failed: return "2fold couldn't look for a new version"
            case .done, .notYet: return "2fold \(updater.currentVersion) is the newest version"
            }
        }
    }

    private var subtitle: String {
        switch updater.installState {
        case .downloading: return "This takes a few seconds."
        case .installing: return "2fold saves your documents, closes and opens again with them."
        case .failed: return "Nothing was changed: 2fold \(updater.currentVersion) keeps running."
        case .idle:
            if updater.release != nil { return "You have \(updater.currentVersion)." }
            switch updater.checkState {
            case .checking: return ""
            case .failed(let message): return message
            case .done, .notYet: return updater.lastCheck.map { "Checked \(UpdateStatusRow.when($0))." } ?? ""
            }
        }
    }

    private func ready(_ release: UpdateFeed) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if !release.notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What's new").font(.callout.weight(.semibold))
                    VStack(alignment: .leading, spacing: 5) {
                        // The notes come from the release page: shown as plain text, never styled.
                        ForEach(Array(release.notes.enumerated()), id: \.offset) { _, note in
                            HStack(alignment: .firstTextBaseline, spacing: 6) {
                                Text(verbatim: "•")
                                Text(verbatim: note).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.callout)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.06)))
                }
            }
            HStack(spacing: 8) {
                Text("Your documents are saved and open again afterwards.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Button("Later", action: close)
                    .keyboardShortcut(.cancelAction)
                Button("Install Now") { updater.install() }
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private func downloading(received: Int64, total: Int64) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                ProgressView(value: total > 0 ? min(1, Double(received) / Double(total)) : 0)
                Text(total > 0 ? "Downloading… \(Self.megabytes(received)) of \(Self.megabytes(total))" : "Downloading…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Spacer()
                Button("Cancel") { updater.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
        }
    }

    private var installing: some View {
        VStack(alignment: .leading, spacing: 6) {
            ProgressView()
                .progressViewStyle(.linear)
            Text("Installing…")
                .font(.callout)
                .foregroundStyle(.secondary)
        }
    }

    private var checking: some View {
        ProgressView()
            .progressViewStyle(.linear)
    }

    private func failed(_ message: String) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(message)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Spacer()
                Button("Open Download Page") {
                    updater.openDownloadPage()
                    close()
                }
                Button("OK", action: close)
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var checkFailed: some View {
        HStack(spacing: 8) {
            Spacer()
            Button("Open Download Page") {
                updater.openDownloadPage()
                close()
            }
            Button("OK", action: close)
                .keyboardShortcut(.defaultAction)
        }
    }

    private var upToDate: some View {
        HStack {
            Spacer()
            Button("OK", action: close)
                .keyboardShortcut(.defaultAction)
        }
    }

    static func megabytes(_ bytes: Int64) -> String {
        String(format: "%.1f MB", Double(bytes) / 1_000_000)
    }
}

/// Settings' Software update section, second line: what the last check found, with Check Now,
/// or Install… once a newer version waits (it opens the update window).
struct UpdateStatusRow: View {
    @ObservedObject var updater: Updater
    let openUpdate: @MainActor () -> Void

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(headline)
                if let detail {
                    Text(detail).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if updater.release != nil {
                Button("Install…", action: openUpdate)
            } else {
                Button("Check Now") { updater.checkNow() }
                    .disabled(updater.checkState == .checking)
            }
        }
    }

    private var headline: String {
        if let release = updater.release { return "2fold \(release.version) is ready" }
        switch updater.checkState {
        case .checking: return "Checking…"
        case .failed(let message): return message
        case .done: return "2fold \(updater.currentVersion) is the newest version"
        case .notYet: return "You have 2fold \(updater.currentVersion)"
        }
    }

    private var detail: String? {
        if updater.release != nil { return "You have \(updater.currentVersion)" }
        if updater.checkState == .checking { return nil }
        guard let last = updater.lastCheck else { return "Not checked yet" }
        return (updater.checkState == .done ? "Checked " : "Last checked ") + Self.when(last)
    }

    /// "today at 10:42", "yesterday at 18:05", or the date.
    static func when(_ date: Date) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        if Calendar.current.isDateInToday(date) { return "today at \(time)" }
        if Calendar.current.isDateInYesterday(date) { return "yesterday at \(time)" }
        return date.formatted(date: .abbreviated, time: .shortened)
    }
}
