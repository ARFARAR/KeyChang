import Foundation

/// One FrequencyWords list (architecture D11, second source): the words a corpus of real,
/// colloquial speech used in one language. An entry is kept only if it is a word of the alphabet
/// given (D3), as it stands («ёлка») or else without its accents ("ete" for «été», D13: no single
/// key types them), so foreign and mixed-script entries never count.
public struct FrequencyDictionary: WordChecker, Sendable {
    public let language: Language
    /// Every kept word → its 1-based position among the kept words, in list order (the list is
    /// sorted by count, so 1 is the most frequent). Only ranks are kept, not counts.
    private let ranks: [String: Int]
    /// The list's most frequent words as listed: by their letters a layout types the list or not.
    private let mostFrequent: [String]

    /// Every kept word; the n-gram model trains on these, each once.
    var words: Set<String> { Set(ranks.keys) }

    /// `text` holds one `word count` entry per line; lines of any other shape are skipped.
    public init(text: String, language: Language, alphabet: Set<Character>) {
        var ranks: [String: Int] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            guard let entry = Self.word(ofEntry: line), let word = Self.kept(entry, by: alphabet) else { continue }
            // A word listed twice (once capitalised or accented) keeps the rank of its first, more frequent entry.
            if ranks[word] == nil { ranks[word] = ranks.count + 1 }
        }
        precondition(!ranks.isEmpty, "the \(language) frequency list yields no words")
        self.language = language
        self.ranks = ranks
        mostFrequent = Self.mostFrequentWords(of: text)
    }

    /// Whether a layout of these letters types the language of `list` (D13): every letter of its most
    /// frequent words, accents and joiners aside.
    public static func isTyped(_ list: String, with letters: Set<Character>) -> Bool {
        areTyped(mostFrequentWords(of: list), with: letters)
    }

    /// The same question about the list this dictionary was built from.
    func isTyped(with letters: Set<Character>) -> Bool {
        Self.areTyped(mostFrequent, with: letters)
    }

    public func isKnown(_ word: String, in language: Language) -> Bool {
        language == self.language && ranks[word] != nil
    }

    /// The word's rank among the kept words, 1 for the most frequent; nil for a word not kept.
    public func rank(of word: String) -> Int? {
        ranks[word]
    }

    /// The lowercased word of a `word count` line; nil for a line of any other shape.
    private static func word(ofEntry line: Substring) -> String? {
        let fields = line.split(whereSeparator: \.isWhitespace)
        guard fields.count == entryFieldCount, let count = Int(fields[1]), count > 0 else { return nil }
        return fields[0].lowercased()
    }

    /// How a dictionary of `alphabet` keeps a listed word: as it stands, else without its accents; nil
    /// when neither is a word of the alphabet.
    static func kept(_ word: String, by alphabet: Set<Character>) -> String? {
        [word, withoutAccents(word)].first { isWord(Array($0), alphabet: alphabet) }
    }

    private static func mostFrequentWords(of list: String) -> [String] {
        list.split(maxSplits: languageProbeLines, whereSeparator: \.isNewline)
            .prefix(languageProbeLines).compactMap(word(ofEntry:))
    }

    private static func areTyped(_ words: [String], with letters: Set<Character>) -> Bool {
        words.allSatisfy { word in
            [word, withoutAccents(word)].contains { $0.allSatisfy { !$0.isLetter || letters.contains($0) } }
        }
    }

    /// «été» → "ete", «cœur» → "coeur": the canonical decomposition without its combining marks, and
    /// the ligatures, which have none, by their letters.
    private static func withoutAccents(_ word: String) -> String {
        var plain = String.UnicodeScalarView()
        for scalar in word.decomposedStringWithCanonicalMapping.unicodeScalars
        where scalar.properties.generalCategory != .nonspacingMark {
            if let letters = ligatureLetters[scalar] {
                plain.append(contentsOf: letters.unicodeScalars)
            } else {
                plain.append(scalar)
            }
        }
        return String(plain)
    }

    /// Letters of `alphabet`, with a joiner allowed only between two of them ("кто-то", D3).
    private static func isWord(_ characters: [Character], alphabet: Set<Character>) -> Bool {
        for (index, character) in characters.enumerated() where !alphabet.contains(character) {
            guard innerJoiners.contains(character),
                  index > characters.startIndex, index < characters.endIndex - 1,
                  alphabet.contains(characters[index - 1]), alphabet.contains(characters[index + 1])
            else { return false }
        }
        return true
    }
}

/// A FrequencyWords line is exactly `word count`.
private let entryFieldCount = 2
/// D13: the 100 most frequent words of a list show nearly every letter of its language (ru: all but
/// «ф», «ц», «ъ»), while rarer ones bring in foreign names and letters.
private let languageProbeLines = 100
/// The French ligatures, one letter each to Unicode, so its decomposition leaves them whole.
private let ligatureLetters: [Unicode.Scalar: String] = ["œ": "oe", "æ": "ae"]
/// Characters that may stand inside a word between two letters (D3): hyphen and both apostrophes.
let innerJoiners: Set<Character> = ["-", "'", "’"]
