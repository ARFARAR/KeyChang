/// The Decider of architecture D3, D4 and D11: at a word boundary, keep the word as typed or type
/// it again in another layout. A word stays when it is right as typed (I3); it converts when its
/// keys type a word of another layout's language, by the dictionaries for long words, by the
/// phrase for short ones (D3), and by the character model for words no dictionary knows (D11); a
/// pair the owner converted by gesture often enough converts before all of it (D4, P15).
/// It never logs and never stores a word (I1); `explain` names the path of each decision (P11).
public struct Decider {
    /// The layouts whose own language has a frequency list, in the order given: only they take part,
    /// as the word model answers for no other language. Every other list whose words a layout's
    /// letters type joins it as an additional language (D13). When the owner switched its own language
    /// off (D15), the first list its letters type stands in for it.
    private let participants: [Participant]
    /// Every layout given, with or without a list.
    private let layoutIDs: Set<LayoutID>
    private let spelling: any WordChecker
    /// The shipped and PATH terms (D4): they protect a typed word only past the guard of P6.
    private let glossary: Glossary
    /// The owner's own terms, his file and what undo learned (D4, D6): they protect always.
    private let ownerGlossary: Glossary
    /// The owner's manual conversions (D4, P15): a solidified pair converts first.
    private let learned: LearnedConversions
    private let model: any WordModel
    private let settings: DeciderSettings

    /// `glossary` holds the shipped and PATH terms, `ownerGlossary` the owner's own; a term of
    /// either is a correction's target with the system layout kept (D4), a two-letter one only from
    /// a typed pair rarer than `shortTermTypedRankFloor` (otherwise only as a frequent word the
    /// phrase reaches, the layout switched). `learned`: the owner's manual conversions (D4, P15).
    /// `languagesOff`: the languages of layouts that have a list but are switched off by the owner
    /// (D15); `dictionaries` and `model` need not hold them.
    public init(
        layouts: [any LayoutTable],
        spelling: any WordChecker,
        dictionaries: [FrequencyDictionary],
        glossary: Glossary,
        ownerGlossary: Glossary = Glossary(text: ""),
        learned: LearnedConversions = LearnedConversions(text: ""),
        model: any WordModel,
        settings: DeciderSettings = .standard,
        languagesOff: Set<Language> = []
    ) {
        var lists: [Language: FrequencyDictionary] = [:]
        for dictionary in dictionaries {
            precondition(lists[dictionary.language] == nil, "two frequency lists for \(dictionary.language)")
            lists[dictionary.language] = dictionary
        }
        precondition(languagesOff.isDisjoint(with: lists.keys), "a frequency list for a language that is off")
        let layoutIDs = Set(layouts.map(\.id))
        precondition(layoutIDs.count == layouts.count, "a layout is given twice")
        participants = layouts.compactMap { table in
            guard lists[table.language] != nil || languagesOff.contains(table.language) else { return nil }
            let letters = table.letters
            let typed = dictionaries.filter { $0.isTyped(with: letters) }
            return (lists[table.language] ?? typed.first).map { own in
                Participant(table: table, dictionary: own, additional: typed.filter { $0.language != own.language })
            }
        }
        self.layoutIDs = layoutIDs
        self.spelling = spelling
        self.glossary = glossary
        self.ownerGlossary = ownerGlossary
        self.learned = learned
        self.model = model
        self.settings = settings
    }

    /// Whether any word can be converted: two layouts take part. With one, no word has anywhere to go (D15).
    public var corrects: Bool {
        participants.count > 1
    }

    public func decide(_ input: WordInput) -> Decision {
        explain(input).decision
    }

    /// `decide`'s decision with the path that led to it (P11): the log names the path, never the
    /// word (I1).
    public func explain(_ input: WordInput) -> (decision: Decision, reason: DecisionReason) {
        precondition(layoutIDs.contains(input.layout), "a word typed in \(input.layout), a layout the Decider was not given")
        precondition(input.typed.map { $0.count == input.keys.count } ?? true, "a typed word needs one text per keystroke")
        guard let source = participants.first(where: { $0.table.id == input.layout }) else { return (.keep, .layoutWithoutList) }
        // D12: the word is what its keys really typed; the tables say only what they type elsewhere.
        guard let typed = input.typed.map(Rendering.init(characters:)) ?? Rendering(input.keys, on: source.table) else {
            return (.keep, .unprintableKey)
        }
        guard !typed.core.isEmpty else { return (.keep, .noLetters) }
        let candidates = participants.compactMap { target -> Candidate? in
            guard target.table.id != source.table.id,
                  let rendering = Rendering(input.keys, on: target.table), rendering.isWord
            else { return nil }
            return Candidate(target: target, rendering: rendering)
        }
        // D4 (P15): the owner's pair, converted by gesture `solidifyCount` times, before every other
        // check, the glossary's protection included, while the keys still type what he converted to.
        // A conversion all in ASCII keeps the system layout, as a term does.
        if let rule = learned.rule(for: typed.core), let candidate = candidates.first(where: { $0.rendering.core == rule }) {
            return (convert(candidate, switchesLayout: !rule.allSatisfy(\.isASCII), learned: true), .learnedConversion)
        }
        guard !typed.characters.contains(where: { $0.contains(where: \.isNumber) }) else { return (.keep, .digits) }
        // «работает» is "hf,jnftn" in ABC: no word there, so nothing to weigh.
        guard !candidates.isEmpty else { return (.keep, .noWordElsewhere) }
        let long = candidates.filter { $0.rendering.letterCount >= settings.minimumLetters }
        return long.isEmpty
            ? decideShort(typed, keys: input.keys, in: source, among: candidates, context: input.context)
            : decideLong(typed, keys: input.keys, in: source, among: long, context: input.context)
    }

    /// D3 and D11 for a word whose keys type a core of `minimumLetters` letters or more in
    /// another layout.
    private func decideLong(
        _ typed: Rendering,
        keys: [Keystroke],
        in source: Participant,
        among candidates: [Candidate],
        context: DecisionContext
    ) -> Explained {
        // I3: right as typed, by the glossary or in a language of its own layout. The glossary is asked first
        // only so the log names the owner's term; either way the word stays. Only a word-shaped core
        // is a word the checkers can judge (WordChecker, D3). Keys at the edge that type punctuation
        // here and letters elsewhere can leave a core of 1–2 letters («всё» typed as "dc`"), which
        // every checker praises (F3): such a core is judged as a short word is, by its rank and by
        // the phrase — after a word of its own language it stays ("km." is no «лью»).
        if isProtected(typed, keys: keys, in: source) { return (.keep, .glossaryProtected) }
        if typed.letterCount < settings.minimumLetters {
            // D13: by the own language alone, or "le", "ne" and "en" would hold back «жду», «эту» and «бут».
            if let rank = source.dictionary.rank(of: typed.core.lowercased()), rank <= settings.shortTypedRankFloor {
                return (.keep, .edgeCoreFrequent)
            }
            if context.previousWordLanguage == source.table.language { return (.keep, .edgeCoreInPhrase) }
        } else if typed.isWord && isKnown(typed.core, in: source, asTyped: typed.core != typed.core.lowercased()) {
            // D3 (2026-11-17): the checker passes almost any 2–6 capitals (K22), so capitals it alone
            // knows, and only as typed, are judged by what their keys type elsewhere — never by the model.
            if typed.isAllCapitals && !isKnown(typed.core, in: source, asTyped: false) {
                return decideCapitals(among: candidates)
            }
            return (.keep, .knownAsTyped)
        }
        // Edge keys typed with Shift held next to a short core type capitals elsewhere around its
        // lowercase letters ("<b>" is «БиЮ», "Ke:" «ЛуЖ»): no word, though the checker or the model
        // may pass it. All capitals stay in reach («ЖКХ» typed with Shift held throughout).
        let candidates = typed.letterCount < settings.minimumLetters
            ? candidates.filter { !$0.rendering.isMixedCase }
            : candidates
        guard !candidates.isEmpty else { return (.keep, .edgeCoreMixedCase) }
        var known: [(candidate: Candidate, switchesLayout: Bool)] = []
        for candidate in candidates {
            let core = candidate.rendering.core
            if glossary.contains(core) || ownerGlossary.contains(core) {
                // D4: a term inside a phrase, even one a dictionary knows too ("git"); the system layout stays.
                known.append((candidate, false))
            } else if isKnown(core, in: candidate.target, asTyped: candidate.rendering.isCapitalised) {
                known.append((candidate, true))
            }
        }
        if known.count > 1 {
            known = known.filter { $0.candidate.target.table.language == context.previousWordLanguage }
            guard known.count == 1 else { return (.keep, .ambiguousTargets) }
            return (convert(known[0].candidate, switchesLayout: known[0].switchesLayout), .phrasePicksTarget)
        }
        if let only = known.first {
            return (convert(only.candidate, switchesLayout: only.switchesLayout),
                    only.switchesLayout ? .knownElsewhere : .glossaryTermElsewhere)
        }
        // D11 source 3: no dictionary knows either side. Not for a dotted abbreviation ("e.g"): the
        // model scores its dots at its floor, which inflates the margin.
        guard !typed.isDottedAbbreviation else { return (.keep, .dottedAbbreviation) }
        let typedScore = plausibility(typed.core, in: source)
        guard typedScore <= settings.implausibleCeiling else { return (.keep, .plausibleAsTyped) }
        let scored = candidates.map { candidate in
            let score = plausibility(candidate.rendering.core, in: candidate.target)
            return (candidate: candidate, margin: score - typedScore)
        }
        guard let best = scored.max(by: { $0.margin < $1.margin }), best.margin >= settings.margin else {
            return (.keep, .marginTooSmall)
        }
        return (convert(best.candidate, switchesLayout: true), .modelConverted)
    }

    /// D3 (2026-11-17) for a word all in capitals the spell checker alone knows, and only as typed
    /// («ФКЬ»): it converts into a glossary term elsewhere, the system layout kept (D4), else into the
    /// best-ranked word of rank `capitalsTargetRankCeiling` or better elsewhere ("ARM"); otherwise it
    /// stays, a real abbreviation («МВД» is "VDL", in no list).
    private func decideCapitals(among candidates: [Candidate]) -> Explained {
        if let term = candidates.first(where: { glossary.contains($0.rendering.core) || ownerGlossary.contains($0.rendering.core) }) {
            return (convert(term, switchesLayout: false), .capitalsGlossaryTerm)
        }
        let ranked = candidates.compactMap { candidate -> (candidate: Candidate, rank: Int)? in
            // D13: by the own language alone, or «МГУ» would be "VUE".
            guard let rank = candidate.target.dictionary.rank(of: candidate.rendering.core.lowercased()),
                  rank <= settings.capitalsTargetRankCeiling
            else { return nil }
            return (candidate, rank)
        }
        guard let best = ranked.min(by: { $0.rank < $1.rank }) else { return (.keep, .knownAsTyped) }
        return (convert(best.candidate, switchesLayout: true), .capitalsFrequentElsewhere)
    }

    /// D3 for a word whose keys type cores of fewer than `minimumLetters` letters in every other
    /// layout: the spell checker cannot judge short words (every lone letter and many letter pairs
    /// pass, F3), so the phrase and the lists decide.
    /// Without the phrase, a two-letter pair that is almost no word as typed («тест вщ» → "do") and
    /// a letter rare as typed, after any word or none ("me z" → «я», "page. F" → «А»), still
    /// convert, each into a frequent word; a pair rarer than `shortTermTypedRankFloor` converts into
    /// a two-letter glossary term («ды» → ls), with or without the phrase.
    private func decideShort(
        _ typed: Rendering,
        keys: [Keystroke],
        in source: Participant,
        among candidates: [Candidate],
        context: DecisionContext
    ) -> Explained {
        // The glossary first, as for long words, so the log names the owner's term.
        if isProtected(typed, keys: keys, in: source) { return (.keep, .shortGlossaryProtected) }
        if isFrequentShortWord(typed, in: source) { return (.keep, .shortFrequentAsTyped) }
        // D4: a two-letter term is meant whatever the phrase («ды» is `ls`); the owner's term first,
        // then the layouts' order. A term that is also a frequent word of its layout's own language (the PATH
        // commands `as`, `at`) is a word first: the rules below convert it with the layout switched.
        if typed.letterCount == pairLetters && isRarer(typed, than: settings.shortTermTypedRankFloor, in: source) {
            let terms = candidates.filter { candidate in
                let core = candidate.rendering.core
                let frequent = candidate.target.dictionary.rank(of: core.lowercased()).map { $0 <= settings.shortWordRankCeiling } ?? false
                return candidate.rendering.letterCount == pairLetters && !frequent
                    && (glossary.contains(core) || ownerGlossary.contains(core))
            }
            if let term = terms.first(where: { ownerGlossary.contains($0.rendering.core) }) ?? terms.first {
                return (convert(term, switchesLayout: false), .shortGlossaryTerm)
            }
        }
        let rarePair = typed.letterCount == pairLetters
            && isRarer(typed, than: settings.shortNoContextTypedRankFloor, in: source)
        let rareLetter = typed.letterCount == singleLetter
            && isRarer(typed, than: settings.singleLetterNoContextTypedRankFloor, in: source)
        // Each candidate in reach, with the ceiling its target must meet and the path's reason; the
        // phrase comes first, so with the phrase the old rule stays.
        let inReach = candidates.compactMap { candidate -> (candidate: Candidate, ceiling: Int, reason: DecisionReason)? in
            let letters = candidate.rendering.letterCount
            if candidate.target.table.language == context.previousWordLanguage {
                return (candidate, settings.shortWordRankCeiling, .shortInPhrase)
            }
            if rarePair && letters == pairLetters { return (candidate, settings.shortWordRankCeiling, .shortRarePair) }
            if rareLetter && letters == singleLetter {
                return (candidate, settings.singleLetterTargetRankCeiling, .shortRareLetter)
            }
            return nil
        }
        guard !inReach.isEmpty else { return (.keep, .shortNoContext) }
        // D13: a typed core of everyday speech («ту», «су») converts only into a word of the target's
        // own language; the additional ones are asked for a core rare in its own, each of whose letters
        // types a letter there («дуб» is no "le,").
        let asksAdditional = source.dictionary.rank(of: typed.core.lowercased()).map { $0 > settings.additionalLanguageTypedRankFloor } ?? true
        let ranked = inReach.compactMap { reach -> (candidate: Candidate, reason: DecisionReason, rank: Int)? in
            let core = reach.candidate.rendering.core.lowercased(), target = reach.candidate.target
            let additional = asksAdditional && reach.candidate.rendering.letterCount == typed.letterCount
            guard let rank = additional ? target.rank(of: core) : target.dictionary.rank(of: core),
                  rank <= reach.ceiling
            else { return nil }
            return (reach.candidate, reach.reason, rank)
        }
        guard let best = ranked.min(by: { $0.rank < $1.rank }) else { return (.keep, .shortTargetRare) }
        return (convert(best.candidate, switchesLayout: true), best.reason)
    }

    /// A typed core rarer than `floor` in every list of its own layout; absent counts as rarer than any
    /// floor. An additional language (D13) speaks only for its everyday words: "ns", rank 28 211 in fr,
    /// is «ты».
    private func isRarer(_ typed: Rendering, than floor: Int, in source: Participant) -> Bool {
        let core = typed.core.lowercased()
        func isPast(_ floor: Int, in dictionary: FrequencyDictionary) -> Bool { dictionary.rank(of: core).map { $0 > floor } ?? true }
        let additionalFloor = min(floor, settings.additionalLanguageTypedRankFloor)
        return isPast(floor, in: source.dictionary) && source.additional.allSatisfy { isPast(additionalFloor, in: $0) }
    }

    /// A short typed core that is right as typed: a word of rank `shortTypedRankFloor` or better in
    /// a list of its own layout (D3).
    private func isFrequentShortWord(_ typed: Rendering, in source: Participant) -> Bool {
        guard let rank = source.rank(of: typed.core.lowercased()) else { return false }
        return rank <= settings.shortTypedRankFloor
    }

    /// D11 source 3 in the best of the layout's languages (D13).
    private func plausibility(_ core: String, in side: Participant) -> Double {
        let lowercased = core.lowercased()
        return side.additional.reduce(model.plausibility(lowercased, in: side.dictionary.language)) {
            max($0, model.plausibility(lowercased, in: $1.language))
        }
    }

    /// D11 sources 1 and 2 in any language of the core's own layout (pitfalls K1, D13): the core
    /// lowercased, and as typed when `asTyped` — the typed word in any mixed case («iPhone»), a
    /// candidate only with just its first letter a capital («Воронеж»): the system spell checker
    /// passes almost every token of 2–6 capitals and many that mix capitals with lowercase letters
    /// («КуЖ», «ЕДжВК», «ГКДы»).
    private func isKnown(_ core: String, in side: Participant, asTyped: Bool) -> Bool {
        let lowercased = core.lowercased()
        return side.dictionaries.contains { dictionary in
            let language = dictionary.language
            return dictionary.isKnown(lowercased, in: language)
                || spelling.isKnown(lowercased, in: language)
                || (asTyped && spelling.isKnown(core, in: language))
        }
    }

    /// D4: the typed core or the whole typed token ("c++", whose core is "c") is one of the owner's
    /// terms, or the core is a shipped or PATH term past the guard of P6 — the keys of that term
    /// type no word of rank `glossaryGuardRank` or better in another layout's list.
    private func isProtected(_ typed: Rendering, keys: [Keystroke], in source: Participant) -> Bool {
        if ownerGlossary.contains(typed.core) || ownerGlossary.contains(typed.characters.joined()) { return true }
        guard glossary.contains(typed.core) else { return false }
        let termKeys = Array(keys[typed.coreKeys])
        return !participants.contains { other in
            guard other.table.id != source.table.id,
                  let rendering = Rendering(termKeys, on: other.table),
                  let rank = other.rank(of: rendering.core.lowercased())
            else { return false }
            return rank <= settings.glossaryGuardRank
        }
    }

    private func convert(_ candidate: Candidate, switchesLayout: Bool, learned: Bool = false) -> Decision {
        .convert(Conversion(
            target: candidate.target.table.id,
            characters: candidate.rendering.characters,
            switchesLayout: switchesLayout,
            learned: learned
        ))
    }
}

/// A decision with the path of the Decider that led to it.
private typealias Explained = (decision: Decision, reason: DecisionReason)

/// A layout that takes part, with the frequency lists of its languages (D13).
private struct Participant {
    let table: any LayoutTable
    /// The list of the layout's own language, or of the one that stands in for it (D15). Its language
    /// is what the lists, the checker and the model are asked in; the phrase is compared by the table's.
    let dictionary: FrequencyDictionary
    /// The lists of its additional languages: the other ones its letters type.
    let additional: [FrequencyDictionary]

    var dictionaries: [FrequencyDictionary] { [dictionary] + additional }

    /// The word's best rank in the lists of the layout's languages; nil when none has it.
    func rank(of word: String) -> Int? {
        dictionaries.compactMap { $0.rank(of: word) }.min()
    }
}

/// Another layout the word could be meant for, and what the word's keys type there.
private struct Candidate {
    let target: Participant
    let rendering: Rendering
}

/// A word's keys as one layout types them (D3), or as they were really typed (D12).
private struct Rendering {
    /// What each key types, in order, punctuation included: a correction types these back key
    /// by key (pitfalls K11).
    let characters: [String]
    /// `wordCore` of the characters.
    let core: String
    /// The keys that type the core.
    let coreKeys: Range<Int>

    /// Nil when a key types nothing printable in this layout.
    init?(_ keys: [Keystroke], on table: any LayoutTable) {
        var characters: [String] = []
        for key in keys {
            guard let character = table.render(key) else { return nil }
            characters.append(character)
        }
        self.init(characters: characters)
    }

    /// `characters`: one text per key.
    init(characters: [String]) {
        core = wordCore(of: characters.joined())
        let lettered = characters.indices.filter { characters[$0].contains(where: \.isLetter) }
        if let first = lettered.first, let last = lettered.last {
            coreKeys = first..<(last + 1)
        } else {
            coreKeys = 0..<0
        }
        self.characters = characters
    }

    /// Letters, with hyphens and apostrophes only inside (D3): the shape of a word.
    var isWord: Bool {
        !core.isEmpty && core.allSatisfy { $0.isLetter || innerJoiners.contains($0) }
    }

    var letterCount: Int {
        core.filter(\.isLetter).count
    }

    /// Its first letter is a capital and no other letter is, as in a name («Воронеж»).
    var isCapitalised: Bool {
        let letters = core.filter(\.isLetter)
        guard let first = letters.first, first.isUppercase else { return false }
        return !letters.dropFirst().contains(where: \.isUppercase)
    }

    /// Every letter a capital, as in «ФКЬ» or "NASA".
    var isAllCapitals: Bool {
        let letters = core.filter(\.isLetter)
        return !letters.isEmpty && letters.allSatisfy(\.isUppercase)
    }

    /// A capital past its first letter and a lowercase letter too, as in «БиЮ» or «ЛуЖ»: neither
    /// Capitalised nor all capitals.
    var isMixedCase: Bool {
        let letters = core.filter(\.isLetter)
        return letters.dropFirst().contains(where: \.isUppercase) && letters.contains(where: \.isLowercase)
    }

    /// Single letters joined by dots, as in "e.g", "u.s.a" or «т.е».
    var isDottedAbbreviation: Bool {
        let parts = core.split(separator: abbreviationDot, omittingEmptySubsequences: false)
        return parts.count > 1 && parts.allSatisfy { $0.count == 1 && $0.allSatisfy(\.isLetter) }
    }
}

/// A word's core (D3, D4): the text between its first and its last letter, punctuation inside
/// kept; empty when there is no letter. The Decider looks a word up by it, and an undo learns it.
func wordCore(of text: String) -> String {
    guard let first = text.firstIndex(where: \.isLetter), let last = text.lastIndex(where: \.isLetter) else {
        return ""
    }
    return String(text[first...last])
}

/// The dot of an abbreviation such as "e.g".
private let abbreviationDot: Character = "."
/// D3 (2026-11-14): two-letter words convert without the phrase when the pair is almost no word…
private let pairLetters = 2
/// …and one-letter words only when the letter is very rare as typed, by their own settings.
private let singleLetter = 1
