/// Every text of the menu (D16), one value a language: a text missing in one does not compile.
struct MenuTexts {
    /// D7: while enabled, the toggle names the next action, "turn off"; `enable` while paused.
    let disable: String
    let enable: String
    /// D7: quits the process.
    let quit: String
    /// D7: shown only while Accessibility is missing.
    let grantAccess: String
    /// D7: the switch of a sound on every correction.
    let sound: String
    /// I7.3: the switch of the ⌘C fallback of D6 step 4, and why it is off unless the owner turns it on.
    let clipboardFallback: String
    let clipboardFallbackToolTip: String
    /// I6: the switch that keeps lists and tables off limits, and why a correction there can do harm.
    let skipListsAndTables: String
    let skipListsAndTablesToolTip: String
    /// D18: the switch of the start at login.
    let launchAtLogin: String
    /// D17: the switch of the daily question for a new version, and what that question tells (I8).
    let checkForUpdates: String
    let checkForUpdatesToolTip: String
    /// D17: the owner's own question, and the menu's first line about it.
    let checkForUpdatesNow: String
    let checkingForUpdates: String
    let upToDate: @Sendable (_ version: String) -> String
    let updateCheckFailed: String
    /// D17: the menu's first line: a new version to install by one click, its installation, its failure.
    let offerUpdate: @Sendable (_ version: String) -> String
    let updating: String
    let updateFailed: String
    /// D15: the submenu of the languages; what one without its layout needs, by System Settings' own names.
    let languages: String
    let noLayoutToolTip: String
    /// D16: the submenu of the menu's own language, and its line for the system's.
    let menuLanguage: String
    let asInTheSystem: String
    /// D7: opens the owner's glossary file (D4) in his editor.
    let openGlossary: String
    /// D7: why nothing is corrected while the Accessibility grant is missing. It names no pane: macOS 27.3 lists
    /// such apps under System & App Protection Override (F23); «Выдать доступ…» opens the right one in either.
    let accessibilityNotice: String
    /// D7: the grant is there but the tap does not run; the reason is logged once, at the failed start:
    /// `make log` reads only its LOG_WINDOW (Makefile), so look further back with `make log LOG_WINDOW=1h`.
    let tapNotRunningNotice: String
    /// D15: the ticked languages leave nothing to convert between.
    let languagesNotice: String
    /// Q3: Secure Input is on and the system names no holder; `secureInputNotice`: its holder keeps it on.
    let secureInputNoticeWithoutHolder: String
    let secureInputNotice: @Sendable (_ holder: String) -> String

    static let russian = MenuTexts(
        disable: "Выключить",
        enable: "Включить",
        quit: "Закрыть",
        grantAccess: "Выдать доступ…",
        sound: "Звук при исправлении",
        clipboardFallback: "Перевод выделения через буфер обмена",
        clipboardFallbackToolTip: "Выключено по умолчанию: выделенный текст проходит через буфер обмена и его историю",
        skipListsAndTables: "Не исправлять в списках и таблицах",
        skipListsAndTablesToolTip: "Буквы там выбирают строку, а Backspace может удалить письмо в Mail",
        launchAtLogin: "Запускать при входе",
        checkForUpdates: "Проверять обновления раз в сутки",
        checkForUpdatesToolTip: "Раз в сутки спрашивает GitHub о новой версии; о вас и о том, что вы печатаете, не отправляется ничего",
        checkForUpdatesNow: "Проверить обновления сейчас",
        checkingForUpdates: "Проверяю обновления…",
        upToDate: { "У вас последняя версия: \($0)" },
        updateCheckFailed: "Не удалось проверить обновления",
        offerUpdate: { "Новая версия \($0)! Обновить?" },
        updating: "Обновляю…",
        updateFailed: "Не удалось обновить. Открыть страницу",
        languages: "Языки",
        noLayoutToolTip: "Включите раскладку этого языка: Системные настройки → Клавиатура → Источники ввода",
        menuLanguage: "Язык меню",
        asInTheSystem: "Как в системе",
        openGlossary: "Открыть глоссарий…",
        accessibilityNotice: "Не исправляю: нет разрешения macOS",
        tapNotRunningNotice: "Не исправляю: перехватчик не запущен, причина в журнале",
        languagesNotice: "Не исправляю: отметьте в «Языках» хотя бы два языка с разными раскладками",
        secureInputNoticeWithoutHolder: "Не исправляю: включён защищённый ввод",
        secureInputNotice: { "Не исправляю: защищённый ввод у «\($0)»" }
    )

    static let english = MenuTexts(
        disable: "Turn Off",
        enable: "Turn On",
        quit: "Quit",
        grantAccess: "Grant Access…",
        sound: "Sound on Correction",
        clipboardFallback: "Convert Selection via Clipboard",
        clipboardFallbackToolTip: "Off by default: the selected text passes through the clipboard and its history",
        skipListsAndTables: "Don’t Correct in Lists and Tables",
        skipListsAndTablesToolTip: "Letters there select a row, and Backspace can delete a message in Mail",
        launchAtLogin: "Launch at Login",
        checkForUpdates: "Check for Updates Daily",
        checkForUpdatesToolTip: "Asks GitHub once a day for a new version; nothing about you or what you type is sent",
        checkForUpdatesNow: "Check for Updates Now",
        checkingForUpdates: "Checking for Updates…",
        upToDate: { "You Have the Latest Version: \($0)" },
        updateCheckFailed: "Could Not Check for Updates",
        offerUpdate: { "New Version \($0)! Update?" },
        updating: "Updating…",
        updateFailed: "Update failed. Open the page",
        languages: "Languages",
        noLayoutToolTip: "Add this language’s layout: System Settings → Keyboard → Input Sources",
        menuLanguage: "Menu Language",
        asInTheSystem: "Same as System",
        openGlossary: "Open Glossary…",
        accessibilityNotice: "Not correcting: macOS permission is missing",
        tapNotRunningNotice: "Not correcting: the event tap is not running, see the log",
        languagesNotice: "Not correcting: in Languages, tick at least two typed on different layouts",
        secureInputNoticeWithoutHolder: "Not correcting: Secure Input is on",
        secureInputNotice: { "Not correcting: Secure Input is held by “\($0)”" }
    )

    static let french = MenuTexts(
        disable: "Désactiver",
        enable: "Activer",
        quit: "Quitter",
        grantAccess: "Donner l’accès…",
        sound: "Son à chaque correction",
        clipboardFallback: "Convertir la sélection via le presse-papiers",
        clipboardFallbackToolTip: "Désactivé par défaut : le texte sélectionné passe par le presse-papiers et son historique",
        skipListsAndTables: "Ne pas corriger dans les listes et les tableaux",
        skipListsAndTablesToolTip: "Les lettres y sélectionnent une ligne, et la touche Retour arrière peut supprimer un message dans Mail",
        launchAtLogin: "Lancer à l’ouverture de session",
        checkForUpdates: "Rechercher les mises à jour chaque jour",
        checkForUpdatesToolTip: "Demande une fois par jour à GitHub s’il existe une nouvelle version. Rien n’est envoyé sur vous ni sur ce que vous tapez",
        checkForUpdatesNow: "Rechercher les mises à jour maintenant",
        checkingForUpdates: "Recherche de mises à jour…",
        upToDate: { "Vous avez la dernière version : \($0)" },
        updateCheckFailed: "Impossible de rechercher les mises à jour",
        offerUpdate: { "Nouvelle version \($0) ! Mettre à jour ?" },
        updating: "Mise à jour…",
        updateFailed: "La mise à jour a échoué. Ouvrir la page",
        languages: "Langues",
        noLayoutToolTip: "Ajoutez la disposition de clavier de cette langue : Réglages Système → Clavier",
        menuLanguage: "Langue du menu",
        asInTheSystem: "Comme le système",
        openGlossary: "Ouvrir le glossaire…",
        accessibilityNotice: "Pas de correction : il manque l’autorisation de macOS",
        tapNotRunningNotice: "Pas de correction : l’intercepteur du clavier ne tourne pas, voir le journal",
        languagesNotice: "Pas de correction : dans « Langues », cochez au moins deux langues de dispositions différentes",
        secureInputNoticeWithoutHolder: "Pas de correction : la saisie sécurisée est active",
        secureInputNotice: { "Pas de correction : saisie sécurisée utilisée par « \($0) »" }
    )
}
