import AppKit
import AudioToolbox
import KeyChangCore
import os

/// The menu-bar item of architecture D7. It renders `MenuModel`'s entries for the state the app
/// reports, asks for that state anew whenever the menu opens or the app says something changed,
/// and hands every choice back to the app. The icon looks off whenever nothing is corrected and
/// flashes on every correction.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    /// AppKit's value for an item without a shortcut.
    private static let noKeyEquivalent = ""
    /// `kAudioServicesPropertyIsUISound` off: the sound plays even with the system's interface sound
    /// effects turned off, as `NSSound` did — the owner switched it on in KeyChang's own menu.
    private static let playsWithInterfaceSoundsOff: UInt32 = 0
    /// The menu's log, under the app's bundle id that `make log` filters on.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName, category: "menu")

    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let correctionSound: SystemSoundID
    private let state: @MainActor () -> MenuState
    private let chose: @MainActor (MenuEntry) -> Void
    private let closed: @MainActor () -> Void

    /// `state` is asked on every render; `chose` gets every entry the owner picks, and the menu
    /// renders again right after it; `closed`: the owner has read the menu.
    init(
        state: @escaping @MainActor () -> MenuState,
        chose: @escaping @MainActor (MenuEntry) -> Void,
        closed: @escaping @MainActor () -> Void
    ) {
        correctionSound = Self.systemSound(named: ShellConstants.correctionSoundName)
        self.state = state
        self.chose = chose
        self.closed = closed
        super.init()
        statusItem.button?.image = Self.menuBarIcon()
        menu.delegate = self
        statusItem.menu = menu
        refresh()
    }

    /// Renders the state the app reports now: the icon and every item.
    func refresh() {
        let current = state()
        statusItem.button?.appearsDisabled = MenuModel.iconAppearsDisabled(for: current)
        menu.removeAllItems()
        for entry in MenuModel.entries(for: current) {
            menu.addItem(Self.item(for: entry, texts: current.menuLanguage.texts, target: self))
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        refresh()
    }

    func menuDidClose(_ menu: NSMenu) {
        closed()
    }

    /// D7: the icon flashes on every correction; with `sound`, the owner hears it too. It runs inside
    /// the correction's effects, before its sentinel can come back: System Sound Services plays
    /// asynchronously and returns at once (P11: with `NSSound.play()` here, live corrections with
    /// the sound on took 135–245 ms against 2–30 ms in the self-test).
    func indicate(withSound sound: Bool) {
        flash()
        if sound { AudioServicesPlaySystemSound(correctionSound) }
    }

    private func flash() {
        statusItem.button?.highlight(true)
        DispatchQueue.main.asyncAfter(deadline: .now() + ShellConstants.flashDuration) { [weak self] in
            MainActor.assumeIsolated { self?.statusItem.button?.highlight(false) }
        }
    }

    @objc private func choose(_ sender: NSMenuItem) {
        guard let entry = sender.representedObject as? MenuEntry else {
            preconditionFailure("menu item \"\(sender.title)\" carries no menu entry")
        }
        chose(entry)
        refresh()
    }

    /// The item of `entry` in the words of `texts` (D16); choosing it reaches `target`'s `choose(_:)`.
    static func item(for entry: MenuEntry, texts: MenuTexts, target: StatusMenu?) -> NSMenuItem {
        switch entry {
        case .notice(let text):
            // No action: the menu shows the line disabled.
            return NSMenuItem(title: text, action: nil, keyEquivalent: noKeyEquivalent)
        case .separator:
            return .separator()
        case .offerUpdate(let version):
            return choice(entry, title: texts.offerUpdate(version.description), target: target)
        case .updateFailed:
            return choice(entry, title: texts.updateFailed, target: target)
        case .toggle(let title):
            return choice(entry, title: title, target: target)
        case .grantAccess:
            return choice(entry, title: texts.grantAccess, target: target)
        case .sound(let checked):
            return choice(entry, title: texts.sound, checked: checked, target: target)
        case .clipboardFallback(let checked):
            let item = choice(entry, title: texts.clipboardFallback, checked: checked, target: target)
            item.toolTip = texts.clipboardFallbackToolTip
            return item
        case .skipListsAndTables(let checked):
            let item = choice(entry, title: texts.skipListsAndTables, checked: checked, target: target)
            item.toolTip = texts.skipListsAndTablesToolTip
            return item
        case .launchAtLogin(let checked):
            return choice(entry, title: texts.launchAtLogin, checked: checked, target: target)
        case .checkForUpdates(let checked):
            let item = choice(entry, title: texts.checkForUpdates, checked: checked, target: target)
            item.toolTip = texts.checkForUpdatesToolTip
            return item
        case .checkNow:
            return choice(entry, title: texts.checkForUpdatesNow, target: target)
        case .languages(let items):
            return submenu(texts.languages, of: items.map(MenuEntry.language), texts: texts, target: target)
        case .language(let line):
            let item = choice(entry, title: line.language.ownName, checked: line.checked, target: target)
            if !line.available {
                // No action: the submenu shows the line disabled.
                item.action = nil
                item.toolTip = texts.noLayoutToolTip
            }
            return item
        case .menuLanguages(let chosen):
            let lines = ([nil] + MenuLanguage.allCases).map { MenuEntry.menuLanguage($0, checked: $0 == chosen) }
            return submenu(texts.menuLanguage, of: lines, texts: texts, target: target)
        case .menuLanguage(let language, let checked):
            let name = language.map { Language($0.rawValue).ownName } ?? texts.asInTheSystem
            return choice(entry, title: name, checked: checked, target: target)
        case .openGlossary:
            return choice(entry, title: texts.openGlossary, target: target)
        case .quit:
            return choice(entry, title: texts.quit, keyEquivalent: ShellConstants.quitKeyEquivalent, target: target)
        }
    }

    private static func submenu(_ title: String, of entries: [MenuEntry], texts: MenuTexts, target: StatusMenu?) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: noKeyEquivalent)
        let submenu = NSMenu()
        for entry in entries { submenu.addItem(Self.item(for: entry, texts: texts, target: target)) }
        item.submenu = submenu
        return item
    }

    private static func choice(
        _ entry: MenuEntry,
        title: String,
        checked: Bool = false,
        keyEquivalent: String = noKeyEquivalent,
        target: StatusMenu?
    ) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(StatusMenu.choose(_:)), keyEquivalent: keyEquivalent)
        item.target = target
        item.representedObject = entry
        item.state = checked ? .on : .off
        return item
    }

    /// The launch stops: the menu cannot be built. The reason goes to the log first.
    private static func launchFails(_ reason: String) -> Never {
        log.fault("\(reason, privacy: .public)")
        fatalError(reason)
    }

    /// The system sound `name` of macOS's own sounds folder, the one `NSSound(named:)` found, prepared
    /// once at launch; whatever its file extension. Fails loud when it cannot be prepared (D7).
    private static func systemSound(named name: String) -> SystemSoundID {
        guard let library = FileManager.default.urls(for: .libraryDirectory, in: .systemDomainMask).first else {
            launchFails("macOS names no system Library folder; the correction sound \(name) cannot be found")
        }
        let folder = library.appendingPathComponent(ShellConstants.systemSoundsFolder, isDirectory: true)
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        } catch {
            launchFails("the system sounds folder \(folder.path) cannot be read: \(error)")
        }
        guard let file = files.first(where: { $0.deletingPathExtension().lastPathComponent == name }) else {
            launchFails("the system sound \(name) is missing from \(folder.path); the correction sound cannot play")
        }
        var sound = SystemSoundID()
        let created = AudioServicesCreateSystemSoundID(file as CFURL, &sound)
        guard created == noErr else {
            launchFails("the system sound \(file.path) cannot be prepared: OSStatus \(created)")
        }
        var isUISound = playsWithInterfaceSoundsOff
        let set = AudioServicesSetProperty(
            kAudioServicesPropertyIsUISound,
            UInt32(MemoryLayout<SystemSoundID>.size), &sound,
            UInt32(MemoryLayout<UInt32>.size), &isUISound
        )
        guard set == noErr else {
            launchFails("the system sound \(file.path) would stay silent with interface sounds off: OSStatus \(set)")
        }
        return sound
    }

    /// The bundle's own SVG as a template image, so the system tints it for a light or dark bar.
    private static func menuBarIcon() -> NSImage {
        let infoKey = ShellConstants.iconFileInfoKey
        guard let name = Bundle.main.object(forInfoDictionaryKey: infoKey) as? String else {
            launchFails("Info.plist has no \(infoKey); the menu-bar icon cannot be found")
        }
        let file = "\(name).\(ShellConstants.iconExtension)"
        guard let url = Bundle.main.url(forResource: name, withExtension: ShellConstants.iconExtension) else {
            launchFails("menu-bar icon \(file) is missing from the bundle's Resources (`make app` copies it)")
        }
        guard let image = NSImage(contentsOf: url) else {
            launchFails("menu-bar icon \(url.path) is not a readable image")
        }
        image.isTemplate = true
        let side = NSStatusBar.system.thickness
        image.size = NSSize(width: side, height: side)
        return image
    }
}
