// HIServices exposes kAXTrustedCheckOptionPrompt as a mutable C global, which Swift 6 strict
// concurrency rejects; the value is a constant in practice (pitfalls K7).
@preconcurrency import ApplicationServices
import AppKit
import CoreGraphics
import Foundation
import KeyChangCore
import KeyChangMac
import os
import ServiceManagement

// P8, P10: asks for Accessibility and reports the permission state (probe S4), runs
// the menu of architecture D7 and, with the grant — at launch or whenever it comes — the event tap
// over its word engine, with the owner's glossary file watched for his edits (D4); the grant is
// watched for the whole run, and the tap stops when it goes. It asks for a new version and installs
// it when the owner says so (`Updates`, D17). After launch nothing the system
// answers is fatal: each error is logged. Fatal at launch only: no bundle; the owner's glossary file
// without a location, the bundle's facts about updates missing or malformed (`Updates`) and the menu
// without its system sound or icon (`StatusMenu`), all logged
// first. A bundled frequency list that yields no words traps, unlogged, at a tap start (Core).
// `--selftest` (`make e2e`) types fixed phrases into its own window and exits 0 when all pass; it
// asks for no new version and leaves the login item alone.

guard let bundleID = Bundle.main.bundleIdentifier else {
    fatalError("KeyChang must be launched as its .app bundle via LaunchServices (`make run`), not as a bare binary")
}
let log = Logger(subsystem: bundleID, category: "permissions")

let promptOption = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
let accessibility = AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary)
let listenEvents = CGPreflightListenEventAccess()
let postEvents = CGPreflightPostEventAccess()

log.notice("accessibility=\(accessibility) listenEvents=\(listenEvents) postEvents=\(postEvents)")

let isSelfTest = CommandLine.arguments.contains(ShellConstants.selfTestArgument)
let launchLog = Logger(subsystem: bundleID, category: "launch")
// The self-test runs with the defaults and leaves the owner's switches alone.
let flagStore: any FlagStore & TextStore = isSelfTest ? TransientFlagStore() : UserDefaults.standard
let pauseSetting = PauseSetting(store: flagStore)
let soundSetting = SoundSetting(store: flagStore)
let clipboardFallback = ClipboardFallbackSetting(store: flagStore)
let listFocus = ListFocusSetting(store: flagStore)
let languages = LanguagesSetting(store: flagStore)
let menuLanguage = MenuLanguageSetting(store: flagStore)
let updateSetting = UpdateSetting(store: flagStore)
/// D18; not asked in self-test mode.
let loginItem = LoginItem(service: SMAppService.mainApp, openSettings: { SMAppService.openSystemSettingsLoginItems() })

/// The owner's glossary file; the self-test's own temporary one in self-test mode.
@MainActor
func glossaryFile() -> GlossaryFile {
    guard !isSelfTest else { return EngineSetup.selfTestGlossaryFile() }
    do {
        return try EngineSetup.ownerGlossaryFile()
    } catch {
        launchLog.error("the owner's glossary file cannot be located: \(String(describing: error), privacy: .public)")
        fatalError("the owner's glossary file cannot be located: \(error)")
    }
}

let glossary = glossaryFile()
// Globals keep the tap's controller and the watcher alive for the whole run: the tap holds its
// controller unretained. The tap is set, and the watcher started, once the Accessibility grant is
// there; the tap is stopped and dropped when the grant goes.
var tap: TapController?
/// The grant as the last look saw it (`lookAtGrant()`).
var grantWatch = GrantWatch()
/// The new version was launched and may listen to the keyboard (D17): no tap starts here meanwhile.
var tapIsHandedOver = false
let glossaryWatcher = GlossaryWatcher(url: glossary.url) { ownerGlossaryChanged() }
// Before the menu, which shows what it offers. The two name each other, so their types are written out.
let updates: Updates = Updates(
    checks: updateSetting.isEnabled,
    offerChanged: { statusMenu.refresh() },
    stopTap: { handTapOver() },
    startTap: { takeTapBack() }
)
// A global keeps the menu alive for the whole run; NSApplication holds no reference to it.
let statusMenu: StatusMenu = StatusMenu(state: { menuState() }, chose: { menuChose($0) }, closed: { updates.answerSeen() })

/// What the menu shows now (D7, Q3); the grant as the watch last saw it, so a tap that does not
/// run is shown only once a start was tried.
@MainActor
func menuState() -> MenuState {
    let chosenMenuLanguage = menuLanguage.chosen
    return MenuState(
        enabled: pauseSetting.isEnabled,
        sound: soundSetting.isEnabled,
        clipboardFallback: clipboardFallback.isEnabled,
        skipListsAndTables: listFocus.isEnabled,
        languages: tap.map { languages.items(for: $0.listedLanguages) } ?? [],
        languagesCorrect: tap?.corrects ?? true,
        menuLanguage: chosenMenuLanguage ?? .ofSystem(),
        chosenMenuLanguage: chosenMenuLanguage,
        accessibilityGranted: grantWatch.granted,
        tapRunning: tap != nil,
        secureInput: tap?.secureInputOn == true ? .on(holder: SecureInputHolder.name()) : .off,
        launchesAtLogin: !isSelfTest && loginItem.isEnabled,
        checksForUpdates: updateSetting.isEnabled,
        update: updates.offer
    )
}

/// Every choice of the menu, applied at once; the flag store keeps the switches (D7, I7.3).
@MainActor
func menuChose(_ entry: MenuEntry) {
    switch entry {
    case .offerUpdate:
        updates.installOffered()
    case .updateFailed:
        updates.openReleasesPage()
    case .toggle:
        pauseSetting.toggle()
        tap?.setPaused(!pauseSetting.isEnabled)
    case .sound:
        soundSetting.toggle()
    case .clipboardFallback:
        clipboardFallback.toggle()
        tap?.selection.clipboardFallbackEnabled = clipboardFallback.isEnabled
    case .skipListsAndTables:
        listFocus.toggle()
        tap?.skipsListsAndTables = listFocus.isEnabled
    case .launchAtLogin:
        toggleLoginItem()
    case .checkForUpdates:
        updateSetting.toggle()
        if !isSelfTest { updates.switched(on: updateSetting.isEnabled) }
    case .checkNow:
        if !isSelfTest { updates.checkNow() }
    case .language(let item):
        languages.choose(item)
        if let tap { useChosenLanguages(in: tap) }
    case .menuLanguage(let language, _):
        menuLanguage.choose(language)
    case .grantAccess:
        requestAccessibility()
    case .openGlossary:
        openGlossary()
    case .quit:
        NSApp.terminate(nil)
    case .notice, .separator, .languages, .menuLanguages:
        preconditionFailure("the menu offers no action for \(entry)")
    }
}

/// «Запускать при входе» (D18); in self-test mode the owner's login item stays as it is.
@MainActor
func toggleLoginItem() {
    guard !isSelfTest else { return }
    do {
        try loginItem.toggle()
        launchLog.notice("launches at login: \(loginItem.isEnabled)")
    } catch {
        launchLog.error("the login item was not changed: \(String(describing: error), privacy: .public)")
        NSSound.beep()
    }
}

/// D15: `controller` decides only in the languages the owner ticked.
@MainActor
func useChosenLanguages(in controller: TapController) {
    controller.use(languages: Set(controller.listedLanguages.map(\.language).filter(languages.isEnabled)))
}

/// «Выдать доступ…» (D7): the system's prompt puts KeyChang into the Accessibility list, and System
/// Settings opens at that list; the re-check started at launch notices the grant.
@MainActor
func requestAccessibility() {
    _ = AXIsProcessTrustedWithOptions([promptOption: true] as CFDictionary)
    guard let pane = URL(string: ShellConstants.accessibilitySettingsURL) else {
        preconditionFailure("\(ShellConstants.accessibilitySettingsURL) is no URL")
    }
    if !NSWorkspace.shared.open(pane) {
        launchLog.error("System Settings did not open at Accessibility")
        NSSound.beep()
    }
}

/// «Открыть глоссарий…» (D4): the owner's file, created with its header if missing, in his editor.
@MainActor
func openGlossary() {
    do {
        try glossary.createIfMissing(header: EngineSetup.ownerGlossaryHeader)
    } catch {
        launchLog.error("the glossary file cannot be created: \(String(describing: error), privacy: .public)")
        NSSound.beep()
        return
    }
    if !NSWorkspace.shared.open(glossary.url) {
        launchLog.error("no app opened the glossary file")
        NSSound.beep()
    }
}

/// D4: every save of the owner's file reaches the word engine at once, without a restart. A file
/// gone from its path comes back with its header, as at launch, and the watcher finds it again.
@MainActor
func ownerGlossaryChanged() {
    guard let tap else { return }
    do {
        tap.replaceOwnerGlossary(with: try glossary.load(creatingWith: EngineSetup.ownerGlossaryHeader),
                                 learned: try glossary.loadConversions())
    } catch {
        launchLog.error("the owner's glossary was not reloaded: \(String(describing: error), privacy: .public)")
    }
}

/// The running tap, or nil with the reason in the log at error level; it traps on nothing the
/// system answers (a bundled list without words still traps in `FrequencyDictionary`), and the
/// menu works either way. The glossary file is watched before the engine reads it, so no edit falls
/// between the two; a file that cannot be created or watched leaves the tap without live reloads.
@MainActor
func startTap() -> TapController? {
    do {
        try glossary.createIfMissing(header: EngineSetup.ownerGlossaryHeader)
        try glossaryWatcher.start()
    } catch {
        launchLog.error("the glossary file is not watched; edits apply at the next start: \(String(describing: error), privacy: .public)")
    }
    let engine: WordEngine
    do {
        engine = try EngineSetup.engine(glossaryFile: glossary, log: launchLog)
    } catch {
        launchLog.error("no tap: the word engine was not built: \(String(describing: error), privacy: .public)")
        return nil
    }
    let tap: TapController
    do {
        tap = try TapController(
            engine: engine,
            glossaryFile: glossary,
            subsystem: bundleID,
            skipsListsAndTables: listFocus.isEnabled
        ) {
            statusMenu.indicate(withSound: soundSetting.isEnabled)
        }
    } catch {
        launchLog.error("no tap: it was not set up: \(String(describing: error), privacy: .public)")
        return nil
    }
    useChosenLanguages(in: tap)
    guard tap.start() else { return nil }
    tap.setPaused(!pauseSetting.isEnabled)
    tap.selection.clipboardFallbackEnabled = clipboardFallback.isEnabled
    tap.secureInputChanged = { _ in statusMenu.refresh() }
    tap.grantLost = { [weak tap] in
        if let tap { grantWent(from: tap) }
    }
    return tap
}

/// The grant went while `controller` ran: it stops for good and logs its counts, the global lets
/// it go, the log says so at fault level and the menu shows it. Nothing for a controller that is no
/// longer the running one.
@MainActor
func grantWent(from controller: TapController) {
    guard controller === tap else { return }
    controller.stop()
    controller.logMetrics()
    tap = nil
    grantWatch.lost()
    launchLog.fault("the Accessibility grant is gone: the tap stopped")
    statusMenu.refresh()
}

/// D17: the tap stops for good and logs its counts before the new version is launched: two versions never
/// listen to the keyboard at once.
@MainActor
func handTapOver() {
    tapIsHandedOver = true
    tap?.stop()
    tap?.logMetrics()
    tap = nil
    launchLog.notice("the tap stopped for the new version")
    statusMenu.refresh()
}

/// The new version does not run: this one listens again. The watch forgets the grant it saw, so the look
/// starts a tap as for a grant that has just come.
@MainActor
func takeTapBack() {
    tapIsHandedOver = false
    grantWatch.lost()
    lookAtGrant()
}

/// One look at the grant (`GrantWatch`), AX trust and the right to post events each asked once: the
/// tap starts when AX trust came and stops when the grant went; the log names both answers, and the
/// menu shows every change of the grant. No look while the tap is handed over (D17).
@MainActor
func lookAtGrant() {
    guard !tapIsHandedOver else { return }
    let trusted = AXIsProcessTrusted()
    let canPost = CGPreflightPostEventAccess()
    let grantedBefore = grantWatch.granted
    let step = grantWatch.look(trusted: trusted, canPost: canPost, tapRunning: tap != nil)
    let changed = grantWatch.granted != grantedBefore
    switch step {
    case .start:
        launchLog.notice("Accessibility granted: starting the tap; canPost=\(canPost)")
        tap = startTap()
    case .stop:
        launchLog.error("the Accessibility grant went: axTrusted=\(trusted) canPost=\(canPost)")
        if let tap { grantWent(from: tap) }
    case .nothing:
        break
    }
    if changed { statusMenu.refresh() }
}

/// The grant is looked at on a fixed interval for the whole run: a grant that comes starts the tap
/// with no relaunch, a grant that goes stops it.
@MainActor
func watchAccessibility() {
    Task { @MainActor in
        while true {
            do {
                try await Task.sleep(for: ShellConstants.accessibilityRecheckInterval)
            } catch {
                preconditionFailure("the Accessibility watch has no one to cancel it, yet it was cancelled: \(error)")
            }
            lookAtGrant()
        }
    }
}

lookAtGrant()
if !grantWatch.granted {
    launchLog.error("no Accessibility grant: no tap until it is granted in System Settings")
}
watchAccessibility()
if !isSelfTest { updates.watch() }

let terminationObserver = NotificationCenter.default.addObserver(
    forName: NSApplication.willTerminateNotification,
    object: nil,
    queue: .main
) { _ in
    MainActor.assumeIsolated { tap?.logMetrics() }
}

if isSelfTest {
    let selfTestLog = Logger(subsystem: bundleID, category: "selftest")
    guard let tap else {
        selfTestLog.error("the self-test needs the tap; see the launch log")
        exit(EXIT_FAILURE)
    }
    Task { @MainActor in
        let allPassed: Bool
        do {
            allPassed = try await SelfTest.run(
                tap: tap,
                glossaryFile: glossary,
                menuState: menuState,
                menuChose: menuChose,
                log: selfTestLog
            )
        } catch {
            selfTestLog.error("selftest stopped: \(String(describing: error), privacy: .public)")
            allPassed = false
        }
        tap.logMetrics()
        glossaryWatcher.stop()
        let folder = glossary.url.deletingLastPathComponent()
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            selfTestLog.error("the self-test's glossary folder was not removed: \(String(describing: error), privacy: .public)")
        }
        exit(allPassed ? EXIT_SUCCESS : EXIT_FAILURE)
    }
}

NSApplication.shared.run()
