/// The Decider's thresholds (architecture D3, D11), calibrated by `make eval` (P6) on the
/// FrequencyWords lists: corpus A is every list word weighted by its count, corpus B the list
/// words of ranks 45 001–50 000 against dictionaries and a model built from ranks 1–45 000.
/// A rank in a layout's list is the best one of the lists of its languages (D13), unless the
/// setting says otherwise. The figures by the values are those of en and ru before French joined.
public struct DeciderSettings: Equatable, Sendable {
    /// Words whose converted core has fewer letters are short words, decided by the phrase (D3).
    public var minimumLetters: Int
    /// Least lead, in nats per symbol, of the converted core's plausibility over the typed one's
    /// for the model to convert a word no dictionary knows (D11).
    public var margin: Double
    /// The model converts only a typed core at most this plausible in its own language: a
    /// plausible unknown word ("blorft") is the owner's, not a wrong layout.
    public var implausibleCeiling: Double
    /// A short word converts only into a word of at most this rank in the target's list.
    public var shortWordRankCeiling: Int
    /// A short word, or a typed core that edge keys leave with fewer than `minimumLetters` letters,
    /// stays when it is a word of at most this rank in its own list (or, for the latter, when the
    /// previous word is in its own language).
    public var shortTypedRankFloor: Int
    /// A two-letter word converts without the phrase (D3, 2026-11-14) when it is rarer than this
    /// rank in its own list, or absent from it ("вщ" → "do").
    public var shortNoContextTypedRankFloor: Int
    /// A one-letter word converts without the phrase, after any word or none (D3, 2026-11-14; owner,
    /// 2026-11-17), when it is rarer than this rank in its own list, or absent from it ("z" → «я»,
    /// "page. F" → «А»); the phrase rule comes first…
    public var singleLetterNoContextTypedRankFloor: Int
    /// …and only into a letter-word of at most this rank in the other list.
    public var singleLetterTargetRankCeiling: Int
    /// A shipped or PATH term protects nothing when its keys type a word of at most this rank in
    /// another layout's list (Homebrew's `lf` is «да»); the owner's own terms protect always.
    public var glossaryGuardRank: Int
    /// A two-letter word converts into a two-letter glossary term, with or without the phrase and
    /// the system layout kept (D3, D4, 2026-11-15), when it is rarer than this rank in its own list,
    /// or absent from it («ды» → ls).
    public var shortTermTypedRankFloor: Int
    /// A word all in capitals that the spell checker alone knows, and only as typed (it passes almost
    /// any 2–6 capitals, K22), converts into a word of at most this rank in another layout's list
    /// («ФКЬ» → ARM; D3, 2026-11-17); into a glossary term elsewhere whatever its rank.
    public var capitalsTargetRankCeiling: Int
    /// A short word converts into a word only an additional language of the target layout makes
    /// frequent (D13) when it is rarer than this rank in the list of its own layout's own language, or
    /// absent from it («вг» → "du"; «ту», «су» stay). Past the same rank an additional language does
    /// not make a typed core a word ("ns" is «ты»).
    public var additionalLanguageTypedRankFloor: Int

    public init(
        minimumLetters: Int,
        margin: Double,
        implausibleCeiling: Double,
        shortWordRankCeiling: Int,
        shortTypedRankFloor: Int,
        shortNoContextTypedRankFloor: Int,
        singleLetterNoContextTypedRankFloor: Int,
        singleLetterTargetRankCeiling: Int,
        glossaryGuardRank: Int,
        shortTermTypedRankFloor: Int,
        capitalsTargetRankCeiling: Int,
        additionalLanguageTypedRankFloor: Int
    ) {
        self.minimumLetters = minimumLetters
        self.margin = margin
        self.implausibleCeiling = implausibleCeiling
        self.shortWordRankCeiling = shortWordRankCeiling
        self.shortTypedRankFloor = shortTypedRankFloor
        self.shortNoContextTypedRankFloor = shortNoContextTypedRankFloor
        self.singleLetterNoContextTypedRankFloor = singleLetterNoContextTypedRankFloor
        self.singleLetterTargetRankCeiling = singleLetterTargetRankCeiling
        self.glossaryGuardRank = glossaryGuardRank
        self.shortTermTypedRankFloor = shortTermTypedRankFloor
        self.capitalsTargetRankCeiling = capitalsTargetRankCeiling
        self.additionalLanguageTypedRankFloor = additionalLanguageTypedRankFloor
    }

    public static let standard = DeciderSettings(
        // D3 parameter table, not swept: the spell checker praises every lone letter and many letter pairs (F3).
        minimumLetters: 3,
        // Corpus B: model false positives start below 1.0 (0.9 adds one per language); 1.25: recall en 97.03, ru 97.25 %.
        margin: 1.25,
        // Corpus B, margin 1.25: −2.0 to no ceiling measure alike, −3.5 costs ru 0.05 pp recall: the strictest free value.
        implausibleCeiling: -3.0,
        // Corpus A short words: recall 100 → 200 en 96.65 → 97.48 %, ru 95.66 → 97.81 %; 300 adds 0.4 / 0.1 pp.
        shortWordRankCeiling: 200,
        // Corpus A: floors 10–500 measure alike; 1000 loses ru 11.4 pp recall, 8.0 of it «в» (its key types "d", en rank 846).
        shortTypedRankFloor: 200,
        // Corpus A pairs, no phrase: 30000 keeps «ща» (20204), "vs" (19064) as typed; recall en 82.75, ru 64.46 % (10000: 96.40 / 77.86).
        shortNoContextTypedRankFloor: 30_000,
        // Corpus A letters, no phrase (after a word of their own language alike), ceiling 50: floors 200–500 measure alike
        // (ru recall 97.53 %); 1000 drops d → в (79.08 %).
        singleLetterNoContextTypedRankFloor: 500,
        // Same, floor 500: ceilings 10 / 25 / 50 / 100: ru recall 77.82 / 90.47 / 97.53 / 98.94 %, en letters typed right converted
        // 0.30 / 0.41 / 0.47 / 0.51 % weighted (50: d c e b f j r z; 100 adds g → п, 81). All en words: 0.029 %.
        singleLetterTargetRankCeiling: 50,
        // As shortWordRankCeiling, so no shipped or PATH term blocks a word the phrase rule converts to (`lf` = «да», rank 14).
        glossaryGuardRank: 200,
        // Keeps every two-letter word among the 5 000 most common of its list (ru_50k: «ой» 573, «ок» 1146, «чё» 2079, «эх» 4763; measured 2026-11-15).
        shortTermTypedRankFloor: 5_000,
        // Not swept, an assumption (architecture parameter table): no list of abbreviations to measure; everyday words only
        // ("arm" 1221, «еды» 1927 in; «тиф» 42210 out), terms through the glossary.
        capitalsTargetRankCeiling: 3_000,
        // Not swept (D13): as shortTermTypedRankFloor, it keeps the short words of everyday speech after a Latin word
        // (ru_50k: «ту» 723, «оу» 1383, «су» 2584, «н» 3895; measured 2026-12-29).
        additionalLanguageTypedRankFloor: 5_000
    )
}
