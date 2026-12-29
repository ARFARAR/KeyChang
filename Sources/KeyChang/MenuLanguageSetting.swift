import Foundation
import KeyChangCore

/// A language the menu speaks (D16), the ones KeyChang corrects; the raw value is its code, in which
/// the choice is stored.
enum MenuLanguage: String, CaseIterable {
    case russian = "ru"
    case english = "en"
    case french = "fr"

    /// The first of `preferences`, the owner's languages as macOS orders them, that the menu knows;
    /// English when it knows none, macOS's own answer while English is offered (probed, 2026-12-29).
    static func ofSystem(preferring preferences: [String] = Locale.preferredLanguages) -> MenuLanguage {
        Bundle.preferredLocalizations(from: allCases.map(\.rawValue), forPreferences: preferences)
            .first.flatMap(MenuLanguage.init(rawValue:)) ?? .english
    }

    var texts: MenuTexts {
        switch self {
        case .russian: .russian
        case .english: .english
        case .french: .french
        }
    }
}

extension Language {
    /// The language's own name for itself, «Русский», for a menu line; a code the system has no name for
    /// shows as it is.
    var ownName: String {
        let locale = Locale(identifier: code)
        let name = locale.localizedString(forLanguageCode: code) ?? code
        return name.prefix(1).uppercased(with: locale) + name.dropFirst()
    }
}

/// The owner's choice of the menu's language (D16). It reads the store on every access and keeps no copy.
struct MenuLanguageSetting {
    private let store: any TextStore

    init(store: any TextStore) {
        self.store = store
    }

    /// Nil: the system's language, also for a stored code the menu lacks, which the log names.
    var chosen: MenuLanguage? {
        guard let code = store.text(forKey: ShellConstants.menuLanguageKey) else { return nil }
        guard let language = MenuLanguage(rawValue: code) else {
            settingsLog.error("the menu has no language \(code, privacy: .public): the system's is shown")
            return nil
        }
        return language
    }

    func choose(_ language: MenuLanguage?) {
        store.setText(language?.rawValue, forKey: ShellConstants.menuLanguageKey)
    }
}
