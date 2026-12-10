import Foundation

/// Watches one file and calls back (once things settle) whenever it changes on disk,
/// including when another app saves by writing a new file and swapping it in.
final class FileWatcher {
    private let currentURL: () -> URL?
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var debounce: DispatchWorkItem?
    private var stopped = false
    private var retryDelay: TimeInterval = 0.5

    init(url: @escaping () -> URL?, onChange: @escaping () -> Void) {
        self.currentURL = url
        self.onChange = onChange
        start()
    }

    deinit { cancelSource() }

    func stop() {
        stopped = true
        debounce?.cancel()
        cancelSource()
    }

    /// The document moved or was renamed: watch the file at its new place.
    func restart() {
        guard !stopped else { return }
        cancelSource()
        start()
    }

    private func start() {
        guard !stopped, let url = currentURL() else { return }
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else {
            // Not there right now (mid-save, or gone). Look again shortly, then less often.
            let delay = retryDelay
            retryDelay = min(retryDelay * 2, 5)
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.source == nil, !self.stopped else { return }
                self.start()
                if self.source != nil { self.fire() }
            }
            return
        }
        retryDelay = 0.5
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd, eventMask: [.write, .extend, .delete, .rename, .attrib, .link, .revoke], queue: .main)
        src.setEventHandler { [weak self, weak src] in
            guard let self, let src else { return }
            let events = src.data
            if events.contains(.delete) || events.contains(.rename) || events.contains(.revoke) {
                // The file was replaced or moved: watch whatever is at the path now.
                self.cancelSource()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                    guard let self, !self.stopped else { return }
                    self.start()
                    self.fire()
                }
            } else {
                self.fire()
            }
        }
        src.setCancelHandler { close(fd) }
        source = src
        src.resume()
    }

    private func cancelSource() {
        source?.cancel()
        source = nil
    }

    private func fire() {
        debounce?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.onChange() }
        debounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12, execute: work)
    }
}
