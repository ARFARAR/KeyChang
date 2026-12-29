import Foundation

/// The new version is in place and the old one lies next to it, until it is known whether the new one runs (D17).
public struct UpdateSwap: Sendable {
    /// Not ".app" at the end: macOS must not take the old version for a second KeyChang.
    private static let backupSuffix = ".previous"

    private let target: URL
    var backup: URL { target.deletingLastPathComponent().appendingPathComponent(backupName, isDirectory: true) }
    var backupName: String { target.lastPathComponent + Self.backupSuffix }

    init(target: URL) {
        self.target = target
    }

    /// The new version runs: the old one goes.
    public func discardOld() throws {
        try FileManager.default.removeItem(at: backup)
    }

    /// The new version does not run: the old one takes its place again.
    public func restoreOld() throws {
        _ = try FileManager.default.replaceItemAt(target, withItemAt: backup)
    }
}
