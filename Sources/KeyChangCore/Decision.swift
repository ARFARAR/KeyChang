/// The Decider's verdict on a finished word (architecture D3, D11).
public enum Decision: Equatable, Sendable {
    case keep
    case convert(Conversion)
}

/// A word to be typed again in another layout.
public struct Conversion: Equatable, Sendable {
    public let target: LayoutID
    /// What each keystroke of the word types in the target layout, one entry per keystroke, in
    /// order: the word is typed back key by key, never as one text event (pitfalls K11).
    public let characters: [String]
    /// D4: false for a glossary term inside a phrase, true for a dictionary word.
    public let switchesLayout: Bool
    /// D4 (P15): made by a rule the owner's manual conversions solidified; undoing it forgets the
    /// pair instead of sending the word to his terms.
    public let learned: Bool

    public init(target: LayoutID, characters: [String], switchesLayout: Bool, learned: Bool = false) {
        self.target = target
        self.characters = characters
        self.switchesLayout = switchesLayout
        self.learned = learned
    }
}

/// What the Decider knows beyond the word itself.
public struct DecisionContext: Equatable, Sendable {
    /// Language of the previous word of the phrase; decides 1–2 letter words (D3).
    public let previousWordLanguage: Language?

    public init(previousWordLanguage: Language?) {
        self.previousWordLanguage = previousWordLanguage
    }
}
