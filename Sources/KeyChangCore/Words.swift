/// "Is this a word of that language?" — one source of architecture D11: the system spell
/// checker, the frequency dictionary, the glossary (D4). Words arrive lowercased; as typed too for a
/// typed word in mixed case («iPhone») and for a candidate whose only capital is its first letter
/// («Воронеж»): letters, with hyphens and apostrophes allowed inside (D3).
public protocol WordChecker {
    func isKnown(_ word: String, in language: Language) -> Bool
}

/// How plausible a string is as a word of a language (D11, the character n-gram model): the mean
/// log-probability per character, higher is more plausible. Scores of different languages are
/// compared only through the Decider's margin, calibrated on the corpus (P6).
public protocol WordModel {
    func plausibility(_ word: String, in language: Language) -> Double
}
