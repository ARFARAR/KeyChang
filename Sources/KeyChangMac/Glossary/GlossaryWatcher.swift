import Foundation

/// Watches the owner's glossary file (architecture D4) so his edits reach the word engine without
/// a restart. Editors save in place (write, extend) or by replacing the file (rename, delete): after
/// a replacement the same path is opened again and watching goes on; while the path stays empty it
/// is tried again every `reopenInterval`. `onChange` runs on the main actor for every event, and
/// once more when a file that was gone is back. Call `stop()` before letting the watcher go.
@MainActor
public final class GlossaryWatcher {
    /// What a save does to the file, in place or by replacing it.
    private static let events: DispatchSource.FileSystemEvent = [.write, .extend, .rename, .delete]
    /// The watched file left its path: the path may hold another file now, or none.
    private static let leavingEvents: DispatchSource.FileSystemEvent = [.rename, .delete]
    /// An editor that deletes before it writes is back within milliseconds; while the path stays
    /// empty, a quarter second costs one failed open a tick.
    private static let reopenInterval = DispatchTimeInterval.milliseconds(250)

    private let url: URL
    private let onChange: @MainActor () -> Void
    private var source: (any DispatchSourceFileSystemObject)?
    /// Raised by every start and stop: a retry armed before it is dropped.
    private var generation = 0

    public init(url: URL, onChange: @escaping @MainActor () -> Void) {
        self.url = url
        self.onChange = onChange
    }

    /// Starts watching the file anew; throws when it cannot be opened.
    public func start() throws {
        stop()
        try watch()
    }

    public func stop() {
        generation += 1
        source?.cancel()
        source = nil
    }

    private func watch() throws {
        let descriptor = open(url.path, O_EVTONLY)
        guard descriptor >= 0 else { throw GlossaryWatcherError.cannotOpen(path: url.path, code: errno) }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: descriptor, eventMask: Self.events, queue: .main)
        source.setEventHandler { [weak self] in
            MainActor.assumeIsolated { self?.changed() }
        }
        source.setCancelHandler { close(descriptor) }
        self.source = source
        source.resume()
    }

    private func changed() {
        guard let source else { return }
        if !source.data.isDisjoint(with: Self.leavingEvents) {
            stop()
            reopen(armedIn: generation, late: false)
        }
        onChange()
    }

    /// Opens the path again; `late` when the file was gone and is back, which is a change too.
    private func reopen(armedIn: Int, late: Bool) {
        guard armedIn == generation, source == nil else { return }
        do {
            try watch()
        } catch {
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.reopenInterval) { [weak self] in
                MainActor.assumeIsolated { self?.reopen(armedIn: armedIn, late: true) }
            }
            return
        }
        if late { onChange() }
    }
}

public enum GlossaryWatcherError: Error, CustomStringConvertible {
    case cannotOpen(path: String, code: Int32)

    public var description: String {
        switch self {
        case let .cannotOpen(path, code):
            "the glossary file \(path) cannot be watched: \(String(cString: strerror(code)))"
        }
    }
}
