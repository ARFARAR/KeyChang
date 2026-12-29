import Foundation

/// The glossary of architecture D4: terms that are right as typed in any language — the shipped
/// `Data/glossary.txt`, the command names of the PATH directories and the owner's file. Terms are
/// kept lowercased, so every lookup ignores case. What a glossary hit means (never corrected; a
/// correction into a term keeps the layout) is the Decider's rule, not this type's.
public struct Glossary: WordChecker, Equatable, Sendable {
    /// A text line whose first non-blank character is this one is a comment.
    private static let commentMarker: Character = "#"

    private let terms: Set<String>

    private init(terms: Set<String>) {
        self.terms = terms
    }

    /// One term per line, trimmed; blank lines, comment lines and the pair lines of the owner's
    /// manual conversions (`LearnedConversions`, D4) are skipped.
    public init(text: String) {
        var terms = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            let term = line.trimmingCharacters(in: .whitespaces)
            guard let first = term.first, first != Self.commentMarker, LearnedConversions.pair(in: line) == nil else { continue }
            terms.insert(term.lowercased())
        }
        self.init(terms: terms)
    }

    /// The names of the executable regular files (symlinks resolved, as in Homebrew's `bin`) in
    /// `directories`, lowercased; only names made of letters, since only those can match a word
    /// (D3). An entry that is a symlink counts as the directory it names. A directory that does not
    /// exist is passed over, as PATH often lists missing ones; an entry that exists but cannot be
    /// listed (a directory this process may not read, a regular file) is passed over and counted
    /// in `skipped`.
    public static func commands(inDirectories directories: [URL]) -> (glossary: Glossary, skipped: Int) {
        var names = Set<String>()
        var skipped = 0
        for directory in directories {
            // The listing does not follow a symlink in the last path component.
            let resolved = directory.resolvingSymlinksInPath()
            let entries: [URL]
            do {
                entries = try FileManager.default.contentsOfDirectory(at: resolved, includingPropertiesForKeys: nil)
            } catch CocoaError.fileReadNoSuchFile {
                continue
            } catch {
                // A symlink still there after resolving names nothing: no directory exists.
                if (try? resolved.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink != true { skipped += 1 }
                continue
            }
            for entry in entries {
                let name = entry.lastPathComponent
                guard name.allSatisfy(\.isLetter), isExecutableFile(entry) else { continue }
                names.insert(name.lowercased())
            }
        }
        return (Glossary(terms: names), skipped)
    }

    /// Whether `entry`, symlinks resolved, is a regular file this process may run. A dangling
    /// symlink, or a file whose attributes cannot be read, names nothing to run.
    private static func isExecutableFile(_ entry: URL) -> Bool {
        guard let values = try? entry.resolvingSymlinksInPath()
            .resourceValues(forKeys: [.isRegularFileKey, .isExecutableKey]) else { return false }
        return values.isRegularFile == true && values.isExecutable == true
    }

    public func contains(_ term: String) -> Bool {
        terms.contains(term.lowercased())
    }

    public func merged(with other: Glossary) -> Glossary {
        Glossary(terms: terms.union(other.terms))
    }

    /// How many terms are `length` characters long: a count for the log, never a term (I1).
    public func termCount(ofLength length: Int) -> Int {
        terms.count { $0.count == length }
    }

    /// A glossary term is right as typed whatever the language (D4).
    public func isKnown(_ word: String, in language: Language) -> Bool {
        contains(word)
    }
}
