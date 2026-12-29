import KeyChangCore

/// One line of the submenu «Языки» (D15): a language, whether the owner ticked it, and whether an enabled
/// layout types it: without one it can be neither used nor ticked.
struct LanguageItem: Equatable {
    let language: Language
    let checked: Bool
    let available: Bool
}

/// The owner's choice of the languages KeyChang corrects between (D15), one flag a language. It reads the
/// store on every access and keeps no copy.
struct LanguagesSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    func isEnabled(_ language: Language) -> Bool {
        store.flag(forKey: ShellConstants.languageKey(language)) ?? ShellConstants.languagesByDefault.contains(language)
    }

    /// The owner chose `item`'s line; one without its layout changes nothing.
    func choose(_ item: LanguageItem) {
        guard item.available else { return }
        store.setFlag(!isEnabled(item.language), forKey: ShellConstants.languageKey(item.language))
    }

    /// The submenu's lines for the languages at hand.
    func items(for languages: [(language: Language, available: Bool)]) -> [LanguageItem] {
        languages.map { LanguageItem(language: $0.language, checked: isEnabled($0.language), available: $0.available) }
    }
}
