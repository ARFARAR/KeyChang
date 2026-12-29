import KeyChangCore

/// The word side of the tap (architecture D3, D4, D11, D13): the layouts, one frequency list per language
/// of theirs that has one (its alphabet from the letters of the layouts that type it), the n-gram model, the two
/// glossaries, the owner's manual conversions and the Decider over them. Rebuilt when the enabled
/// layouts change (D2); the owner's glossary grows when he undoes a correction (D6), his conversions
/// change with every count (P15), and both are replaced when he edits his file (D4). The languages he
/// chose (D15) only pick which of the lists the Decider gets: every list and the model stay built. A
/// class, so the session's `decide` always asks the current Decider without the session losing
/// its state.
public final class WordEngine {
    public let layouts: [any LayoutTable]
    /// The shipped and PATH terms: fixed while the app runs.
    public let glossary: Glossary
    /// The owner's own terms: his file and what undo learned.
    public private(set) var ownerGlossary: Glossary
    /// The owner's manual conversions (D4, P15): his file's last section.
    public private(set) var learned: LearnedConversions
    /// Every frequency list at hand, by language, whether a layout uses it or not.
    private let lists: [Language: String]
    private let spelling: any WordChecker
    /// The alphabet of every language that takes part.
    private let alphabets: [Language: Set<Character>]
    private let dictionaries: [FrequencyDictionary]
    private let model: NGramModel
    /// The languages the owner chose (D15); nil, every one, until `use(languages:)`.
    private var chosen: Set<Language>?
    private var decider: Decider
    /// Words this engine's Decider judged: the tap compares it around a boundary to log one the
    /// session settled without asking (P11).
    public private(set) var decisions = 0

    public convenience init(
        layouts: [any LayoutTable],
        lists: [Language: String],
        spelling: any WordChecker,
        glossary: Glossary,
        ownerGlossary: Glossary,
        learned: LearnedConversions = LearnedConversions(text: "")
    ) {
        self.init(layouts: layouts, lists: lists, spelling: spelling, glossary: glossary, ownerGlossary: ownerGlossary,
                  learned: learned, chosen: nil, previous: nil)
    }

    /// `previous` lends its lists and model when the languages and alphabets are unchanged (ABC
    /// swapped for U.S.): building the model takes a noticeable fraction of a second (F14).
    private init(
        layouts: [any LayoutTable],
        lists: [Language: String],
        spelling: any WordChecker,
        glossary: Glossary,
        ownerGlossary: Glossary,
        learned: LearnedConversions,
        chosen: Set<Language>?,
        previous: WordEngine?
    ) {
        var alphabets: [Language: Set<Character>] = [:]
        // The layouts' own languages in the order of their first layout, then the additional ones by code.
        var participants: [(language: Language, list: String)] = []
        func join(_ language: Language, _ list: String, _ letters: Set<Character>) {
            if alphabets[language] == nil { participants.append((language, list)) }
            alphabets[language, default: []].formUnion(letters)
        }
        let taking = layouts.filter { lists[$0.language] != nil }.map { (language: $0.language, letters: $0.letters) }
        for layout in taking { join(layout.language, lists[layout.language]!, layout.letters) }
        // D13: a layout of a language without a list takes no part, whatever its letters type.
        for (language, list) in lists.sorted(by: { $0.key.code < $1.key.code }) {
            for layout in taking where layout.language != language && FrequencyDictionary.isTyped(list, with: layout.letters) {
                join(language, list, layout.letters)
            }
        }
        if let previous, previous.alphabets == alphabets {
            dictionaries = previous.dictionaries
            model = previous.model
        } else {
            dictionaries = participants.map {
                FrequencyDictionary(text: $0.list, language: $0.language, alphabet: alphabets[$0.language, default: []])
            }
            model = NGramModel(dictionaries: dictionaries)
        }
        self.layouts = layouts
        self.glossary = glossary
        self.ownerGlossary = ownerGlossary
        self.learned = learned
        self.lists = lists
        self.spelling = spelling
        self.alphabets = alphabets
        self.chosen = chosen
        decider = Self.decider(layouts, spelling, dictionaries, chosen, glossary, ownerGlossary, learned, model)
    }

    /// The languages that take part in decisions: those of a layout with a frequency list, then the
    /// additional ones such a layout's letters type (D13); of these only the owner's choice (D15).
    public var languages: [Language] {
        Self.inUse(dictionaries, chosen).map(\.language)
    }

    /// The language of every list at hand by code (D15), used by a layout or not; `available`: an enabled
    /// layout types it.
    public var listedLanguages: [(language: Language, available: Bool)] {
        lists.keys.sorted { $0.code < $1.code }.map { ($0, alphabets[$0] != nil) }
    }

    /// Whether the languages in use leave anything to convert between (D15).
    public var corrects: Bool {
        decider.corrects
    }

    /// The owner's choice (D15): from now on the Decider knows no other language. The lists and the
    /// model stay built, so it takes effect at once; every later change of the engine keeps it.
    public func use(languages: Set<Language>) {
        chosen = languages
        decider = Self.decider(layouts, spelling, dictionaries, chosen, glossary, ownerGlossary, learned, model)
    }

    /// The same lists, spelling, both glossaries, the owner's conversions and languages over `layouts`.
    public func rebuilt(for layouts: [any LayoutTable]) -> WordEngine {
        WordEngine(layouts: layouts, lists: lists, spelling: spelling, glossary: glossary, ownerGlossary: ownerGlossary,
                   learned: learned, chosen: chosen, previous: self)
    }

    /// The owner's term joins his glossary: from now on it is right as typed (D4).
    public func learn(_ term: String) {
        ownerGlossary = ownerGlossary.merged(with: Glossary(text: term))
        decider = Self.decider(layouts, spelling, dictionaries, chosen, glossary, ownerGlossary, learned, model)
    }

    /// The owner's terms anew, as after he edited his file (D4): a term he deleted protects
    /// nothing any more; the shipped and PATH terms stay.
    public func replaceOwnerGlossary(with ownerGlossary: Glossary) {
        self.ownerGlossary = ownerGlossary
        decider = Self.decider(layouts, spelling, dictionaries, chosen, glossary, ownerGlossary, learned, model)
    }

    /// The owner's conversions anew (D4, P15): after a count or a forget, or as his edited file holds them.
    public func replaceLearned(with learned: LearnedConversions) {
        self.learned = learned
        decider = Self.decider(layouts, spelling, dictionaries, chosen, glossary, ownerGlossary, learned, model)
    }

    public func decide(_ input: WordInput) -> Decision {
        explain(input).decision
    }

    /// The decision and the Decider's path to it (P11); counted in `decisions`.
    public func explain(_ input: WordInput) -> (decision: Decision, reason: DecisionReason) {
        decisions += 1
        return decider.explain(input)
    }

    /// The dictionaries of the languages the owner chose (D15), all of them until he does.
    private static func inUse(_ dictionaries: [FrequencyDictionary], _ chosen: Set<Language>?) -> [FrequencyDictionary] {
        dictionaries.filter { chosen?.contains($0.language) ?? true }
    }

    private static func decider(
        _ layouts: [any LayoutTable],
        _ spelling: any WordChecker,
        _ dictionaries: [FrequencyDictionary],
        _ chosen: Set<Language>?,
        _ glossary: Glossary,
        _ ownerGlossary: Glossary,
        _ learned: LearnedConversions,
        _ model: NGramModel
    ) -> Decider {
        let used = inUse(dictionaries, chosen)
        return Decider(layouts: layouts, spelling: spelling, dictionaries: used, glossary: glossary,
                       ownerGlossary: ownerGlossary, learned: learned, model: model, settings: .standard,
                       languagesOff: Set(dictionaries.map(\.language)).subtracting(used.map(\.language)))
    }
}
