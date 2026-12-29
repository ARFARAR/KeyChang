import KeyChangUpdate

/// Whether macOS holds Secure Event Input (open question Q3): no key reaches the tap then.
enum SecureInputState: Equatable {
    case off
    /// `holder`: the app that turned it on, when the system names it.
    case on(holder: String?)
}

/// Everything the menu of architecture D7 shows, asked anew whenever it is rendered.
struct MenuState: Equatable {
    var enabled: Bool
    var sound: Bool
    var clipboardFallback: Bool
    var skipListsAndTables: Bool
    /// The lines of «Языки» (D15); empty without a running tap, which knows the layouts.
    var languages: [LanguageItem]
    /// Whether the ticked languages leave anything to convert between (D15); true without a running tap.
    var languagesCorrect: Bool
    /// The language the menu speaks now, and the one the owner chose, nil for the system's (D16).
    var menuLanguage: MenuLanguage
    var chosenMenuLanguage: MenuLanguage?
    var accessibilityGranted: Bool
    /// Whether the event tap runs; with the grant it may still have failed to start.
    var tapRunning: Bool
    var secureInput: SecureInputState
    /// Whether macOS starts the app at login (D18); macOS's own answer.
    var launchesAtLogin: Bool
    var checksForUpdates: Bool
    /// What there is to say about a new version (D17).
    var update: UpdateOffer
}

/// One line of the menu; every entry but a notice, a separator and a submenu is something to choose.
enum MenuEntry: Equatable {
    /// D17: a newer version, installed when chosen; and an installation that failed, whose page opens.
    case offerUpdate(AppVersion)
    case updateFailed
    case toggle(title: String)
    /// Why nothing is corrected now, or how it stands with an update: a line to read, not to click.
    case notice(String)
    case grantAccess
    case sound(checked: Bool)
    case clipboardFallback(checked: Bool)
    case skipListsAndTables(checked: Bool)
    case launchAtLogin(checked: Bool)
    case checkForUpdates(checked: Bool)
    /// D17: the owner asks for a new version now.
    case checkNow
    /// The submenu «Языки» (D15) with its lines.
    case languages([LanguageItem])
    /// One line of that submenu.
    case language(LanguageItem)
    /// The submenu «Язык меню» (D16).
    case menuLanguages(chosen: MenuLanguage?)
    /// One line of that submenu; nil, the system's language.
    case menuLanguage(MenuLanguage?, checked: Bool)
    case openGlossary
    case separator
    case quit
}

/// The menu of architecture D7 as data: the status menu renders exactly these entries.
enum MenuModel {
    /// News of a version comes first of all (D17). Then why nothing is corrected: the missing grant with the
    /// item that asks for it, or, with the grant, a tap that does not run or too few languages (D15); then
    /// Secure Input (Q3); then the everyday menu.
    static func entries(for state: MenuState) -> [MenuEntry] {
        let texts = state.menuLanguage.texts
        var entries: [MenuEntry] = []
        switch state.update {
        case .none: break
        case .available(let version): entries.append(.offerUpdate(version))
        case .installing: entries.append(.notice(texts.updating))
        case .failed: entries.append(.updateFailed)
        case .checking: entries.append(.notice(texts.checkingForUpdates))
        case .upToDate(let version): entries.append(.notice(texts.upToDate(version.description)))
        case .checkFailed: entries.append(.notice(texts.updateCheckFailed))
        }
        if !state.accessibilityGranted {
            entries += [.notice(texts.accessibilityNotice), .grantAccess]
        } else if !state.tapRunning {
            entries.append(.notice(texts.tapNotRunningNotice))
        } else if !state.languagesCorrect {
            entries.append(.notice(texts.languagesNotice))
        }
        if case .on(let holder) = state.secureInput {
            entries.append(.notice(holder.map(texts.secureInputNotice) ?? texts.secureInputNoticeWithoutHolder))
        }
        entries += [
            .toggle(title: state.enabled ? texts.disable : texts.enable),
            .separator,
            .sound(checked: state.sound),
            .clipboardFallback(checked: state.clipboardFallback),
            .skipListsAndTables(checked: state.skipListsAndTables),
            .launchAtLogin(checked: state.launchesAtLogin),
            .checkForUpdates(checked: state.checksForUpdates),
            .checkNow,
        ]
        if !state.languages.isEmpty { entries.append(.languages(state.languages)) }
        entries += [.menuLanguages(chosen: state.chosenMenuLanguage), .openGlossary, .separator, .quit]
        return entries
    }

    /// D7: the icon looks off whenever nothing is corrected — paused, without the grant, without a
    /// running tap or two languages to convert between, or while Secure Input is on.
    static func iconAppearsDisabled(for state: MenuState) -> Bool {
        !state.enabled || !state.accessibilityGranted || !state.tapRunning || !state.languagesCorrect
            || state.secureInput != .off
    }
}
