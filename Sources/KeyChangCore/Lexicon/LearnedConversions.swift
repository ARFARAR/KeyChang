import Foundation

/// The owner's manual conversions of architecture D4 (P15): for each word he converted by gesture and
/// left standing, its core as typed, the core its keys typed in the other layout and how often. At
/// `solidifyCount` a pair is a rule the Decider applies before anything else. Kept in his glossary
/// file, in a last section `written(into:)` rewrites while his own lines stay as they are (I1).
/// Lookups are case-sensitive: «ытса» and «Ытса» are two pairs.
public struct LearnedConversions: Equatable, Sendable {
    /// The owner's number (D4, 2026-11-17): the tenth conversion makes the rule.
    public static let solidifyCount = 10
    /// The section's first line: a comment, so `Glossary(text:)` skips it.
    public static let sectionHeader =
        "# Kept by KeyChang: \"typed -> converted count\" per word you converted by gesture; delete a line or edit its count."

    /// Between what was typed and what it became, alone in a pair line.
    static let arrow = "->"
    /// A pair line's fields, split at whitespace: typed, the arrow, converted, count.
    private static let fieldCount = 4
    /// The line break the section is written with; lines are read at any newline.
    private static let lineBreak = "\n"
    /// Between a pair line's fields, as written; read at any whitespace.
    private static let fieldSeparator = " "

    private struct Entry: Equatable, Sendable {
        let converted: String
        var count: Int
    }

    /// What was typed → what it became and how often.
    private var entries: [String: Entry] = [:]

    /// Every well-formed pair line in `text`, wherever it stands; of two lines for the same typed
    /// core the later one counts. Every other line is no pair.
    public init(text: String) {
        for line in text.split(whereSeparator: \.isNewline) {
            guard let pair = Self.pair(in: line) else { continue }
            entries[pair.typed] = Entry(converted: pair.converted, count: pair.count)
        }
    }

    /// How often `typed` was converted into its recorded conversion; 0 for no pair.
    public func count(of typed: String) -> Int {
        entries[typed]?.count ?? 0
    }

    /// The conversion of `typed` once it was converted `solidifyCount` times or more; nil otherwise.
    public func rule(for typed: String) -> String? {
        guard let entry = entries[typed], entry.count >= Self.solidifyCount else { return nil }
        return entry.converted
    }

    /// One more conversion of `typed` into `converted`; a conversion into anything else starts over
    /// at one. Both must be writable as one pair line (`isWritable`).
    public func counting(typed: String, converted: String) -> LearnedConversions {
        precondition(Self.isWritable(typed) && Self.isWritable(converted), "a pair that cannot be written as one line")
        var learned = self
        let count = entries[typed].map { $0.converted == converted ? $0.count + 1 : 1 } ?? 1
        learned.entries[typed] = Entry(converted: converted, count: count)
        return learned
    }

    /// The count of `typed` back to 0, its line kept: the owner undid the rule's correction (D4).
    public func forgetting(typed: String) -> LearnedConversions {
        var learned = self
        learned.entries[typed]?.count = 0
        return learned
    }

    /// `text` with every section header and pair line taken out, the other lines in their order and
    /// as they were (joined by "\n"), then the section once at the end: its header and the pairs
    /// sorted by what was typed. A last line without a line break gets one; no pairs, no section.
    public func written(into text: String) -> String {
        var lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
        // The break after the last line ends that line: it starts none.
        let endsWithBreak = text.last?.isNewline == true
        if text.isEmpty || endsWithBreak { lines.removeLast() }
        let owners = lines.filter { !Self.isSectionLine($0) }.map(String.init)
        guard !entries.isEmpty else {
            return owners.isEmpty ? "" : owners.joined(separator: Self.lineBreak) + (endsWithBreak ? Self.lineBreak : "")
        }
        let pairs = entries.sorted { $0.key < $1.key }.map { typed, entry in
            [typed, Self.arrow, entry.converted, String(entry.count)].joined(separator: Self.fieldSeparator)
        }
        return (owners + [Self.sectionHeader] + pairs).joined(separator: Self.lineBreak) + Self.lineBreak
    }

    /// The pair a line holds: exactly `typed -> converted count`, the count a non-negative decimal
    /// integer, the arrow once; nil for any other line.
    static func pair(in line: Substring) -> (typed: String, converted: String, count: Int)? {
        let fields = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == fieldCount, fields[1] == arrow, isWritable(fields[0]), isWritable(fields[2]),
              fields[3].allSatisfy({ $0.isASCII && $0.isNumber }), let count = Int(fields[3])
        else { return nil }
        return (fields[0], fields[2], count)
    }

    /// Text that reads back as one field of a pair line: not empty, no whitespace, no arrow.
    static func isWritable(_ text: String) -> Bool {
        !text.isEmpty && !text.contains(where: \.isWhitespace) && !text.contains(arrow)
    }

    private static func isSectionLine(_ line: Substring) -> Bool {
        line.trimmingCharacters(in: .whitespaces) == sectionHeader || pair(in: line) != nil
    }
}
