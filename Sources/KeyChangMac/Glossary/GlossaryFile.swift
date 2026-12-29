import Foundation
import KeyChangCore

/// The owner's glossary file of architecture D4: one term per line, read at launch and after every
/// change (`GlossaryWatcher`); undoing an automatic correction by gesture appends the word to it (D6),
/// and his manual conversions are counted in its last section (P15). The only place KeyChang writes
/// a word to disk, and only one the owner sent there or converted himself (I1).
public struct GlossaryFile: Sendable {
    public let url: URL

    public init(url: URL) {
        self.url = url
    }

    /// The file's terms. A missing file is created first, with its folder, holding `header`.
    public func load(creatingWith header: String) throws -> Glossary {
        try createIfMissing(header: header)
        return Glossary(text: try String(contentsOf: url, encoding: .utf8))
    }

    /// Creates the file, with its folder, holding `header`; an existing file is left as it is.
    public func createIfMissing(header: String) throws {
        guard !FileManager.default.fileExists(atPath: url.path) else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(header.utf8).write(to: url, options: .withoutOverwriting)
    }

    /// Appends `term`, lowercased, on a line of its own, even when the owner's last line has no
    /// line break; nothing when the file already holds it, as `Glossary(text:)` reads the file.
    public func append(_ term: String) throws {
        let text = try String(contentsOf: url, encoding: .utf8)
        guard !Glossary(text: text).contains(term) else { return }
        let separator = text.isEmpty || text.hasSuffix(Self.lineBreak) ? "" : Self.lineBreak
        try (text + separator + term.lowercased() + Self.lineBreak).write(to: url, atomically: true, encoding: .utf8)
    }

    /// The owner's manual conversions (D4, P15): the pair lines of the file, wherever they stand.
    public func loadConversions() throws -> LearnedConversions {
        LearnedConversions(text: try String(contentsOf: url, encoding: .utf8))
    }

    /// One more conversion of `typed` into `converted`, written into the file's last section; the
    /// pairs as the file now holds them.
    public func count(typed: String, converted: String) throws -> LearnedConversions {
        try rewriteConversions { $0.counting(typed: typed, converted: converted) }
    }

    /// The pair of `typed` back to 0 in the file, its line kept; the pairs as the file now holds them.
    public func forget(typed: String) throws -> LearnedConversions {
        try rewriteConversions { $0.forgetting(typed: typed) }
    }

    /// Reads the file, changes its pairs and writes it back at once: the owner's lines as they were,
    /// the section at the end (`LearnedConversions.written(into:)`).
    private func rewriteConversions(_ change: (LearnedConversions) -> LearnedConversions) throws -> LearnedConversions {
        let text = try String(contentsOf: url, encoding: .utf8)
        let learned = change(LearnedConversions(text: text))
        try learned.written(into: text).write(to: url, atomically: true, encoding: .utf8)
        return learned
    }

    /// Glossary(text:) splits lines on any newline; the file is written with this one.
    private static let lineBreak = "\n"
}
