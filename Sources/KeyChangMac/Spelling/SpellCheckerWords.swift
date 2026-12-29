import AppKit
import KeyChangCore

/// `WordChecker` over the system spell checker, the first source of architecture D11. Callers
/// pass words rendered by a layout that types that language (D13): the checker praises foreign
/// scripts and lone letters (pitfalls K1).
public final class SpellCheckerWords: @MainActor WordChecker {
    private let document = NSSpellChecker.uniqueSpellDocumentTag()

    public init() {}

    @MainActor
    public func isKnown(_ word: String, in language: Language) -> Bool {
        NSSpellChecker.shared.checkSpelling(
            of: word,
            startingAt: 0,
            language: language.code,
            wrap: false,
            inSpellDocumentWithTag: document,
            wordCount: nil
        ).location == NSNotFound
    }
}
