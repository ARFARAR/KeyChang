import Dispatch
import KeyChangCore

/// Every literal of the menu-bar shell (architecture D7) but the menu's texts (`MenuTexts`), in one place.
enum ShellConstants {
    /// UserDefaults key of the pause switch; renaming it silently resets every owner's pause.
    static let enabledKey = "enabled"
    /// A fresh install (nothing stored) starts enabled.
    static let enabledByDefault = true
    /// UserDefaults key of the ⌘C fallback switch of D6 step 4, toggled from the menu.
    static let clipboardFallbackKey = "clipboardFallback"
    /// I7.3: our ⌘C puts the selection into clipboard history and Universal Clipboard, so the
    /// fallback stays off until the owner turns it on.
    static let clipboardFallbackByDefault = false
    /// UserDefaults key of the switch that keeps lists and tables off limits (I6); renaming it
    /// silently resets the owner's choice.
    static let skipListsAndTablesKey = "skipListsAndTables"
    /// On by default: in Mail's message list the Delete key deletes the selected message, and a
    /// correction erases with Backspace (knowledge of macOS, not measured).
    static let skipListsAndTablesByDefault = true
    /// D15: ticked until the owner chooses; French costs Russian a few words (D13).
    static let languagesByDefault: Set<Language> = [Language("en"), Language("fr"), Language("ru")]

    /// UserDefaults key of one language's tick (D15), `language.ru`; renaming it silently resets the
    /// owner's choice.
    static func languageKey(_ language: Language) -> String {
        "language.\(language.code)"
    }

    /// UserDefaults key of the menu's language (D16), unset for the system's; renaming it silently
    /// resets the owner's choice.
    static let menuLanguageKey = "menuLanguage"
    /// UserDefaults key of the correction sound switch; renaming it silently resets the owner's choice.
    static let soundKey = "sound"
    /// D7: «Звук при исправлении» is off by default.
    static let soundByDefault = false
    /// UserDefaults key of the switch «Проверять обновления раз в сутки» (D17); renaming it silently resets the
    /// owner's choice.
    static let checkForUpdatesKey = "checkForUpdates"
    /// D17: on by default, so a new version is heard of at all; the question carries nothing but the app's name (I8).
    static let checkForUpdatesByDefault = true
    /// Info.plist keys of the app's own version, of the address that names the latest release, and of the page
    /// for a person; the bundle's signature seals them (D17).
    static let versionInfoKey = "CFBundleShortVersionString"
    static let updateFeedInfoKey = "KeyChangUpdateFeed"
    static let releasesPageInfoKey = "KeyChangReleasesPage"
    /// How often the app looks whether it is time to ask (D17): a question that failed, as at login before
    /// the network, is asked again this soon, and the daily one is late by no more.
    static let updateLookInterval = Duration.seconds(10 * 60)
    /// A new version that still runs this long after its launch has read its bundle and started its tap:
    /// the old one goes (D17). Nothing is corrected meanwhile if it does not run, so no longer.
    static let updateSettleTime = Duration.seconds(3)
    /// The standard macOS quit shortcut, ⌘Q.
    static let quitKeyEquivalent = "q"
    /// System Settings at the list of apps that may control the Mac: Accessibility, since macOS 27.3 System & App
    /// Protection Override under the same anchor (F23); the URL scheme System Settings registers.
    static let accessibilitySettingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
    /// The Accessibility grant is looked at this often for the whole run: the owner comes back from
    /// System Settings to a working app within a second, a grant seen to go stops the tap within
    /// one, and a look is two cheap TCC lookups.
    static let accessibilityRecheckInterval = Duration.seconds(1)
    /// D7: a short system sound of /System/Library/Sounds; the status menu fails at launch without it.
    static let correctionSoundName = "Tink"
    /// The folder of macOS's own sounds inside the system Library, where `correctionSoundName` lies.
    static let systemSoundsFolder = "Sounds"
    /// Info.plist key naming the icon; bundle facts live in Bundle/Info.plist only (D8).
    static let iconFileInfoKey = "CFBundleIconFile"
    /// `make app` copies Bundle/AppIcon.svg as is; NSImage renders SVG natively.
    static let iconExtension = "svg"
    /// D7: long enough to catch the eye at the edge of sight, gone before the next word is typed.
    static let flashDuration = DispatchTimeInterval.milliseconds(200)
    /// Launch argument of the self-test (`make e2e`); the Makefile's APP_SELFTEST_ARG holds the same string.
    static let selfTestArgument = "--selftest"
}
