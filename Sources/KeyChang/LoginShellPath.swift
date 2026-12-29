import Foundation
import os

/// The PATH of the owner's login shell (architecture D4), read at every tap start: an app started by
/// LaunchServices inherits launchd's short PATH, not the one the owner's terminal uses.
enum LoginShellPath {
    /// The environment variable naming the owner's shell.
    private static let shellVariable = "SHELL"
    /// Login shell, then the command to run: understood by sh, bash, zsh and fish.
    private static let shellFlags = ["-l", "-c"]
    /// Prints PATH last and without a line break: whatever a login script prints comes before it.
    private static let printPath = "printf '%s' \"$PATH\""
    /// The separator of PATH entries.
    private static let separator: Character = ":"
    /// A PATH lists directories: a last line without one is no PATH.
    private static let directoryMark: Character = "/"

    /// The owner's login shell: `$SHELL`, else the user database's entry; nil when neither names one.
    static func ownersShell() -> URL? {
        if let shell = ProcessInfo.processInfo.environment[shellVariable], !shell.isEmpty {
            return URL(fileURLWithPath: shell)
        }
        guard let entry = getpwuid(getuid()), let shell = entry.pointee.pw_shell else { return nil }
        return URL(fileURLWithPath: String(cString: shell))
    }

    /// PATH as `shell -l -c` prints it; throws when the shell fails, prints no path or is still
    /// running after `timeout`.
    static func read(shell: URL, timeout: DispatchTimeInterval) throws -> String {
        let process = Process()
        process.executableURL = shell
        process.arguments = shellFlags + [printPath]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        let reader = output.fileHandleForReading
        let collected = OSAllocatedUnfairLock(initialState: Data())
        let finished = DispatchSemaphore(value: 0)
        try process.run()
        // Read off the caller's thread: a process a login script leaves running can hold the pipe open.
        DispatchQueue.global(qos: .userInitiated).async {
            let data = reader.readDataToEndOfFile()
            collected.withLock { $0 = data }
            finished.signal()
        }
        guard finished.wait(timeout: .now() + timeout) == .success else {
            process.terminate()
            throw LoginShellError.timedOut(shell.path)
        }
        process.waitUntilExit()
        guard process.terminationStatus == EXIT_SUCCESS else {
            throw LoginShellError.failed(shell.path, process.terminationStatus)
        }
        let text = String(decoding: collected.withLock { $0 }, as: UTF8.self)
        guard let path = text.split(whereSeparator: \.isNewline).last, path.contains(directoryMark) else {
            throw LoginShellError.noPath(shell.path)
        }
        return String(path)
    }

    /// The directories PATH lists, in order; empty entries are skipped.
    static func directories(of path: String) -> [URL] {
        path.split(separator: separator).map { URL(fileURLWithPath: String($0), isDirectory: true) }
    }
}

enum LoginShellError: Error, CustomStringConvertible {
    case timedOut(String)
    case failed(String, Int32)
    case noPath(String)

    var description: String {
        switch self {
        case let .timedOut(shell):
            "\(shell) -l did not print PATH in time"
        case let .failed(shell, status):
            "\(shell) -l exited with status \(status)"
        case let .noPath(shell):
            "\(shell) -l printed no PATH"
        }
    }
}
