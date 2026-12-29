import AppKit
import Carbon
import KeyChangCore

/// The keyboard input sources of this Mac by layout id (architecture D2, D5, D6): which one is
/// current, and selecting one. TIS is main thread only (TextInputSources.h).
@MainActor
public enum InputSources {
    /// The id of the current keyboard input source; nil when the system names none.
    public static func currentID() -> LayoutID? {
        current().flatMap(id)
    }

    /// The current keyboard input source itself, so the self-test can put it back.
    public static func current() -> TISInputSource? {
        TISCopyCurrentKeyboardInputSource()?.takeRetainedValue()
    }

    /// Selects the enabled input source `layout`.
    public static func select(_ layout: LayoutID) throws {
        let filter = [kTISPropertyInputSourceID as String: layout.rawValue] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        guard let source = sources.first else { throw InputSourceError.notEnabled(layout) }
        try select(source)
    }

    public static func select(_ source: TISInputSource) throws {
        let status = TISSelectInputSource(source)
        guard status == noErr else {
            throw InputSourceError.selectFailed(id(source)?.rawValue ?? "without an id", status)
        }
    }

    private static func id(_ source: TISInputSource) -> LayoutID? {
        guard let pointer = TISGetInputSourceProperty(source, kTISPropertyInputSourceID) else { return nil }
        return LayoutID(Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String)
    }
}

public enum InputSourceError: Error, CustomStringConvertible {
    case notEnabled(LayoutID)
    case selectFailed(String, OSStatus)

    public var description: String {
        switch self {
        case let .notEnabled(layout):
            "input source \(layout) is not enabled"
        case let .selectFailed(source, status):
            "TISSelectInputSource(\(source)) failed: OSStatus \(status)"
        }
    }
}

/// Calls `action` on every posting of the distributed notification `name`, also while the app is
/// inactive: AppKit suspends distributed delivery for an inactive app, and a menu-bar app is
/// inactive nearly always (DistributedNotificationCenter.suspended).
@MainActor
final class DistributedObserver: NSObject {
    private let action: @MainActor () -> Void

    init(name: CFString, action: @escaping @MainActor () -> Void) {
        self.action = action
        super.init()
        DistributedNotificationCenter.default().addObserver(
            self,
            selector: #selector(fire),
            name: Notification.Name(name as String),
            object: nil,
            suspensionBehavior: .deliverImmediately
        )
    }

    @objc private func fire(_ notification: Notification) {
        action()
    }
}
