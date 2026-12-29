/// Why the Decider kept or converted a word (P11): one case per path of `Decider`, so the log can
/// name the cause of a miss without the word (I1). The raw values are the log's tokens: lowercase
/// ASCII words joined by hyphens; renaming one breaks the owner's searches of old logs.
public enum DecisionReason: String, Equatable, Sendable, CaseIterable {
    // Kept before any rule: there is nothing to judge.

    /// The word's layout has no frequency list: its language takes no part (D11).
    case layoutWithoutList = "layout-without-list"
    /// A key types nothing printable in the word's own layout.
    case unprintableKey = "unprintable-key"
    /// No letter as typed: punctuation only.
    case noLetters = "no-letters"
    /// A key types a digit (D3).
    case digits = "digits"

    /// The keys type a word in no other layout with a list («работает» is "hf,jnftn").
    case noWordElsewhere = "no-word-elsewhere"

    // Before every other rule, the glossary's protection included.

    /// Converted by the owner's learned pair: typed exactly so, converted by gesture
    /// `LearnedConversions.solidifyCount` times, its keys still type the recorded core (D4, P15).
    case learnedConversion = "learned-conversion"

    // Long words: the keys type a core of `minimumLetters` letters or more in another layout.

    /// Kept: a glossary term as typed, not guarded off by a frequent word elsewhere (D4).
    case glossaryProtected = "glossary-protected"
    /// Kept: edge keys leave a 1–2 letter typed core, a frequent word of its layout's own language.
    case edgeCoreFrequent = "edge-core-frequent"
    /// Kept: edge keys leave a 1–2 letter typed core, after a word of its own language.
    case edgeCoreInPhrase = "edge-core-in-phrase"
    /// Kept: edge keys leave a 1–2 letter typed core, and every other layout's core of
    /// `minimumLetters` letters or more mixes capitals past its first letter with lowercase letters
    /// («БиЮ» for "<b>", 2026-11-15).
    case edgeCoreMixedCase = "edge-core-mixed-case"
    /// Kept: known in a language of its own layout (I3).
    case knownAsTyped = "known-as-typed"
    /// Converted into a glossary term, the system layout kept (D4): a word all in capitals the spell
    /// checker alone knows, and only as typed (D3, 2026-11-17).
    case capitalsGlossaryTerm = "capitals-glossary-term"
    /// Converted: a word all in capitals the spell checker alone knows, and only as typed, types a
    /// word of rank `capitalsTargetRankCeiling` or better elsewhere (D3, 2026-11-17).
    case capitalsFrequentElsewhere = "capitals-frequent-elsewhere"
    /// Converted: one other layout knows the word in a language of its own, by a list or the spell checker.
    case knownElsewhere = "known-elsewhere"
    /// Converted into a glossary term; the system layout stays (D4).
    case glossaryTermElsewhere = "glossary-term-elsewhere"
    /// Converted: several other layouts know the word, and the phrase's language picks one.
    case phrasePicksTarget = "phrase-picks-target"
    /// Kept: several other layouts know the word, and the phrase picks none of them.
    case ambiguousTargets = "ambiguous-targets"
    /// Kept: no dictionary knows either side, and the typed core is a dotted abbreviation.
    case dottedAbbreviation = "dotted-abbreviation"
    /// Kept: the model finds the typed core more plausible than `implausibleCeiling` (D11).
    case plausibleAsTyped = "plausible-as-typed"
    /// Kept: no other layout's core leads the typed one by `margin` (D11).
    case marginTooSmall = "margin-too-small"
    /// Converted by the character model (D11 source 3).
    case modelConverted = "model-converted"

    // Short words: the keys type cores of fewer than `minimumLetters` letters in every other layout (D3).

    /// Kept: a glossary term as typed, not guarded off by a frequent word elsewhere (D4).
    case shortGlossaryProtected = "short-glossary-protected"
    /// Kept: a word of rank `shortTypedRankFloor` or better in a list of its own layout.
    case shortFrequentAsTyped = "short-frequent-as-typed"
    /// Converted into a two-letter glossary term, with or without the phrase: the typed pair is
    /// rarer than `shortTermTypedRankFloor`; the system layout stays (D4, 2026-11-15).
    case shortGlossaryTerm = "short-glossary-term"
    /// Kept: no other layout's word is in the phrase's language, and the word is no rare pair.
    case shortNoContext = "short-no-context"
    /// Kept: the other layouts' words in reach rank worse than `shortWordRankCeiling` or are unlisted.
    case shortTargetRare = "short-target-rare"
    /// Converted into a frequent word of the phrase's language.
    case shortInPhrase = "short-in-phrase"
    /// Converted without the phrase: a pair almost no word as typed (D3, 2026-11-14).
    case shortRarePair = "short-rare-pair"
    /// Converted without the phrase, after any word or none: a letter rare as typed, into one of the
    /// most frequent letter-words of the other language (D3, 2026-11-14; owner, 2026-11-17).
    case shortRareLetter = "short-rare-letter"
}
