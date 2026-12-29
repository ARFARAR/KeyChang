import AppKit
import CoreGraphics

/// Who keeps Secure Event Input on (open question Q3), best effort, for the menu's notice.
public enum SecureInputHolder {
    /// The session dictionary's key for the holder's process id. Undocumented: no header declares
    /// it; CoreGraphics exports it as the symbol `kCGSSessionSecureInputPID` (CoreGraphics.tbd),
    /// whose value is this string (checked 2026-11-14). When macOS drops it, no one is named.
    private static let processIDKey = "kCGSSessionSecureInputPID"

    /// The holder's app name; nil when the system names no process or the process is no app.
    @MainActor
    public static func name() -> String? {
        guard let session = CGSessionCopyCurrentDictionary() as? [String: Any],
              let processID = session[processIDKey] as? pid_t else { return nil }
        return NSRunningApplication(processIdentifier: processID)?.localizedName
    }
}
