import Foundation
import os

/// Where the pause switch keeps its one truth: UserDefaults in the app, memory in tests.
protocol FlagStore: AnyObject {
    func flag(forKey key: String) -> Bool?
    func setFlag(_ value: Bool, forKey key: String)
}

/// The same for a setting that is a text (D16); nil is unset.
protocol TextStore: AnyObject {
    func text(forKey key: String) -> String?
    func setText(_ value: String?, forKey key: String)
}

/// The settings' log, under the app's bundle id that `make log` filters on; under the process
/// name where there is no bundle (tests).
let settingsLog = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName,
    category: "settings"
)

extension UserDefaults: FlagStore {
    /// A stored value that is no Bool reads as unset, and the log says so: the sound flag is read
    /// inside the tap callback on every correction. A number is no Bool, 0 and 1 included.
    func flag(forKey key: String) -> Bool? {
        guard let stored = object(forKey: key) else { return nil }
        guard CFGetTypeID(stored as CFTypeRef) == CFBooleanGetTypeID(), let flag = stored as? Bool else {
            settingsLog.error("UserDefaults key \(key, privacy: .public) holds a \(String(describing: type(of: stored)), privacy: .public), not a Bool: read as unset")
            return nil
        }
        return flag
    }

    func setFlag(_ value: Bool, forKey key: String) {
        set(value, forKey: key)
    }
}

extension UserDefaults: TextStore {
    /// A stored value that is no text reads as unset, and the log says so.
    func text(forKey key: String) -> String? {
        guard let stored = object(forKey: key) else { return nil }
        guard let text = stored as? String else {
            settingsLog.error("UserDefaults key \(key, privacy: .public) holds a \(String(describing: type(of: stored)), privacy: .public), not a text: read as unset")
            return nil
        }
        return text
    }

    func setText(_ value: String?, forKey key: String) {
        set(value, forKey: key)
    }
}

/// A store that lives as long as the process: the self-test runs enabled whatever the owner chose,
/// and leaves the owner's choice untouched.
final class TransientFlagStore: FlagStore, TextStore {
    private var flags: [String: Bool] = [:]
    private var texts: [String: String] = [:]

    func flag(forKey key: String) -> Bool? {
        flags[key]
    }

    func setFlag(_ value: Bool, forKey key: String) {
        flags[key] = value
    }

    func text(forKey key: String) -> String? {
        texts[key]
    }

    func setText(_ value: String?, forKey key: String) {
        texts[key] = value
    }
}

/// The pause switch of architecture D7. It reads the store on every access and keeps no copy.
struct PauseSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    var isEnabled: Bool {
        store.flag(forKey: ShellConstants.enabledKey) ?? ShellConstants.enabledByDefault
    }

    func toggle() {
        store.setFlag(!isEnabled, forKey: ShellConstants.enabledKey)
    }
}
