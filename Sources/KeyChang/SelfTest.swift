import AppKit
import Carbon
import KeyChangCore
import KeyChangMac
import os

/// `--selftest` (P8, `make e2e`): types fixed phrases into the app's own window through untagged
/// events, at a typist's pace and faster, and compares what the window shows (D3–D6, I5, I6), a
/// word the gesture undid staying as typed afterwards; every pace starts with nothing learned. In
/// its table, which shows no text, it compares the tap's counts: no correction while the owner's
/// switch keeps lists off limits, one with it off; every typing case sets that switch through the
/// app's menu and checks it reached the tap and the menu's state, and likewise the languages (D15):
/// Russian and English but for the cases that name others. Then
/// it converts fixed selections by the gesture: through AX in an editable and a read-only text view,
/// three times through the clipboard with the fallback switched on, once with it off (D6 step 4,
/// I7.3). Last, once, the learned conversions (D4, P15): a word converted by the gesture counts in
/// the self-test's glossary file, a taken-back one does not, at `solidifyCount` the word converts by
/// itself (another case does not), and the gesture after that forgets the pair.
/// It takes the focus by clicking its own window (pitfalls K12) and stops when the focus is
/// not its own before a case's keys or before a gesture; the focus is not checked between the keys
/// of one case. It puts the input source and the owner's pasteboard back at the end, and writes only
/// its own temporary glossary file, never the owner's. Logs its own fixed test data only: what its
/// window holds only when that is the expected phrase (`reported`).
@MainActor
enum SelfTest {
    private typealias Target = SelfTestTarget

    private enum Ending {
        case none
        /// Return right after the word, at the typing pace (D3).
        case returnKey
        /// Double right ⌥ in a row, each once the correction before it settled (D6).
        case gestures(Int)
    }

    private struct Case {
        let layout: LayoutID
        let typed: String
        /// The places in `typed` of the keys pressed with left ⌥ (D12): «é» is ⌥E, then E.
        var optionKeys: Set<Int> = []
        var ending = Ending.none
        var target = Target.textView
        /// What the text view holds before, put there by `show` with the caret at its end: never typed.
        var shown = ""
        /// Backspaces posted before `typed`, followed by `personsPause`.
        var erases = 0
        /// The owner's switch that keeps lists and tables off limits (I6) during the case, set through
        /// the app's menu; on, as by default, unless set.
        var skipsListsAndTables = true
        /// The languages ticked (D15) during the case, set through the app's menu; those of the default
        /// unless set.
        var languages = ShellConstants.languagesByDefault
        /// Empty in a table, which shows no text.
        let expected: String
        /// The input source the case must end in; nil when it does not matter.
        var expectedLayout: LayoutID?
        /// What a table case checks instead of text: by how many the tap's corrections rise, and
        /// whether its `listFocusWords` rises; nil when the counts do not matter.
        var expectedCounts: (corrections: Int, listFocusWordsRise: Bool)?
    }

    /// The EN and RU layouts of the owner's Mac (architecture F1).
    static let abc = LayoutID("com.apple.keylayout.ABC")
    static let russian = LayoutID("com.apple.keylayout.RussianWin")
    /// What the French cases tick (D15).
    private static let withFrench = ShellConstants.languagesByDefault.union([Language("fr")])

    /// P15 (D4): the word of the learned-conversion steps: «ытса» typed on RussianWin, meant as "sncf". In no
    /// frequency list and no glossary, and the app leaves it as typed, so only the gesture converts it until
    /// its rule does; `SelfTestLearnedWordTests` pins this with the live spell checker. All in ASCII, the
    /// rule's conversion keeps the layout.
    static let learnedTyped = "ытса"
    static let learnedConverted = "sncf"
    /// The same keys, the first one shifted: another pair, out of the rule's reach (D4).
    static let learnedCapitalised = "Ытса"

    /// The learned-conversion steps, in this order on one fresh glossary, once at the typist's pace:
    /// `solidifyCount` gestures at every pace would add about a minute.
    private enum LearnedStep: CaseIterable {
        /// Converted by the gesture and left standing by a Space: the file counts the pair once.
        case counted
        /// Converted and taken back by the next gesture: the count stays.
        case takenBack
        /// Converted by hand until the count is `solidifyCount`; typed again, it converts by itself
        /// and the layout stays.
        case solidified
        /// While the rule holds, the word with a capital first letter stays as typed.
        case otherCase
        /// The gesture right after the rule's correction brings the word back and forgets the pair;
        /// typed again, it stays.
        case forgotten
    }

    /// Fixed test data. After a correction the layout is switched, so the following keys already
    /// come out in the target language.
    private static let cases = [
        Case(layout: abc, typed: "ghbdtn rfr ltkf ", expected: "привет как дела "),
        Case(layout: russian, typed: "рщц ше цшдд цщкл ", expected: "how it will work "),
        Case(layout: abc, typed: "hello world ", expected: "hello world "),
        Case(layout: russian, typed: "привет мир ", expected: "привет мир "),
        Case(layout: abc, typed: "Ghbdtn ", expected: "Привет "),
        Case(layout: abc, typed: "lj,hsq ", expected: "добрый "),
        Case(layout: russian, typed: "вщтэе ", expected: "don't "),
        Case(layout: abc, typed: "rnj-nj ", expected: "кто-то "),
        // D4: a glossary term inside a phrase keeps the layout.
        Case(layout: russian, typed: "пше ", expected: "git ", expectedLayout: russian),
        // D12: a word with a letter typed through ⌥ stays: its last «e» is no «у».
        Case(layout: abc, typed: "eetee ", optionKeys: [0, 3], expected: "été ", expectedLayout: abc),
        Case(layout: abc, typed: "ca ", optionKeys: [0], expected: "ça ", expectedLayout: abc),
        // D13: French on ABC.
        Case(layout: russian, typed: "ищтощгк ", languages: withFrench, expected: "bonjour ", expectedLayout: abc),
        Case(layout: russian, typed: "сэуые ", languages: withFrench, expected: "c'est ", expectedLayout: abc),
        // D15: a French word stays only while French is on; off, its keys mean «угу».
        Case(layout: abc, typed: "eue ", languages: withFrench, expected: "eue ", expectedLayout: abc),
        Case(layout: abc, typed: "eue ", expected: "угу ", expectedLayout: russian),
        // D15: with one language ticked nothing is corrected.
        Case(layout: abc, typed: "ghbdtn ", languages: [Language("en")], expected: "ghbdtn ", expectedLayout: abc),
        // D3: Return ends the word without a correction.
        Case(layout: abc, typed: "ghbdtn", ending: .returnKey, expected: "ghbdtn\n"),
        // I6: what is typed into a password field stays as typed; before the undo below, so the
        // word is not yet one the round taught.
        Case(layout: abc, typed: "ghbdtn ", target: .passwordField, expected: "ghbdtn "),
        // D3, D4: a rare pair becomes a two-letter term («ды» is `ls`), the layout kept.
        Case(layout: russian, typed: "ды ", expected: "ls ", expectedLayout: russian),
        // Backspace past text the session never saw, one more than there is: the caret is at the
        // field's start, so the word is whole and corrected. Before the undo below, as the next two.
        Case(layout: abc, typed: "ghbdtn ", shown: "abc", erases: 4, expected: "привет ", expectedLayout: russian),
        // I6: in a table, with the owner's switch on, nothing is corrected and the list is counted…
        Case(layout: abc, typed: "ghbdtn ", target: .table, expected: "", expectedLayout: abc,
             expectedCounts: (corrections: 0, listFocusWordsRise: true)),
        // …and with it off a table is like any field.
        Case(layout: abc, typed: "ghbdtn ", target: .table, skipsListsAndTables: false, expected: "",
             expectedLayout: russian, expectedCounts: (corrections: 1, listFocusWordsRise: false)),
        // D6: gestures in a row turn the last word there and back, never the one before it.
        Case(layout: abc, typed: "hello world ", ending: .gestures(2), expected: "hello world ", expectedLayout: abc),
        Case(layout: abc, typed: "hello world ", ending: .gestures(3), expected: "hello цщкдв ", expectedLayout: russian),
        // D4, D6: a correction taken back and brought back teaches nothing: the word is corrected again.
        Case(layout: abc, typed: "ghbdtn ", ending: .gestures(2), expected: "привет ", expectedLayout: russian),
        Case(layout: abc, typed: "ghbdtn ", expected: "привет ", expectedLayout: russian),
        // D6: the gesture undoes the correction and switches the layout back.
        Case(layout: abc, typed: "ghbdtn ", ending: .gestures(1), expected: "ghbdtn ", expectedLayout: abc),
        // D4, D6: the word the undo just taught stays as typed.
        Case(layout: abc, typed: "ghbdtn ", expected: "ghbdtn ", expectedLayout: abc),
    ]
    /// What the pasteboard must hold after a selection case.
    private enum PasteboardCheck {
        case notInvolved
        /// The marker is back: the service wrote the saved items back after its ⌘C.
        case markerRestored
        /// Nothing was written at all.
        case markerUntouched
    }

    /// D6 step 4: the text view holds `text`, all of it selected or only the caret at its end, and
    /// the gesture converts it; the self-test types no keys here, so the case runs once, not at
    /// every delay.
    private struct SelectionCase {
        let text: String
        let selectsAll: Bool
        /// The service is forced to the clipboard path, and the pasteboard holds the marker before.
        let viaClipboard: Bool
        let expected: String
        let expectedLayout: LayoutID
        /// The service's counts of which exactly one must rise.
        let outcomes: [KeyPath<SelectionMetrics, Int>]
        let pasteboard: PasteboardCheck
        var target = Target.textView
        /// The owner's ⌘C fallback switch (I7.3) during the case; off, as by default, unless set.
        var clipboardFallback = false
    }

    /// Fixed test data; every selection case starts in ABC.
    private static let selectionCases = [
        // The AX path: the text view takes the AX set (or ignores it and the text is typed over).
        SelectionCase(text: "ghbdtn vbh", selectsAll: true, viaClipboard: false, expected: "привет мир",
                      expectedLayout: russian, outcomes: [\.axSet, \.typedOver], pasteboard: .notInvolved),
        SelectionCase(text: "ghbdtn vbh", selectsAll: true, viaClipboard: true, expected: "привет мир",
                      expectedLayout: russian, outcomes: [\.clipboard], pasteboard: .markerRestored,
                      clipboardFallback: true),
        // Several lines are never typed: a Return could send a chat message.
        SelectionCase(text: "ghbdtn\nvbh", selectsAll: true, viaClipboard: true, expected: "ghbdtn\nvbh",
                      expectedLayout: abc, outcomes: [\.gaveUp], pasteboard: .markerRestored,
                      clipboardFallback: true),
        // No selection: ⌘C copies nothing, and nothing is written back.
        SelectionCase(text: "ghbdtn vbh", selectsAll: false, viaClipboard: true, expected: "ghbdtn vbh",
                      expectedLayout: abc, outcomes: [\.empty], pasteboard: .markerUntouched,
                      clipboardFallback: true),
        // Read-only text takes no set and no typing: on a web page the keys would be shortcuts.
        SelectionCase(text: "ghbdtn vbh", selectsAll: true, viaClipboard: false, expected: "ghbdtn vbh",
                      expectedLayout: abc, outcomes: [\.notEditable], pasteboard: .notInvolved,
                      target: .readOnlyTextView),
        // I7.3: with the fallback off, as by default, no ⌘C at all.
        SelectionCase(text: "ghbdtn vbh", selectsAll: true, viaClipboard: true, expected: "ghbdtn vbh",
                      expectedLayout: abc, outcomes: [\.clipboardDisabled], pasteboard: .markerUntouched),
    ]
    /// What the pasteboard holds before a clipboard case; fixed test data.
    private static let pasteboardMarker = "KeyChang self-test pasteboard marker"
    /// After the gesture the service's outcome is polled up to selectionPolls times,
    /// focusPollInterval apart (3 s): far beyond its 500 ms wait for ⌘C.
    private static let selectionPolls = 60
    /// A typist's delay between keys, the first pace and that of the learned-conversion steps.
    private static let typistsPaceMs = 40
    /// Per-key delays: a typist, a fast burst, and everything at once.
    private static let perKeyDelaysMs = [typistsPaceMs, 8, 0]
    private nonisolated static let millisecondsPerSecond = 1000.0
    /// Time for a layout switch and its notification to land before the click.
    private static let layoutSwitchSettle = Duration.milliseconds(200)
    /// Time after the focus came for the activation's notification to land before the first key.
    private static let focusSettle = Duration.milliseconds(200)
    /// Time after the last key for corrections, sentinels and replays to finish: twice the deadline.
    private static let typingSettle = Duration.milliseconds(600)
    /// After a click the focus is polled up to focusPolls times, focusPollInterval apart (2 s).
    private static let focusPollInterval = Duration.milliseconds(50)
    private static let focusPolls = 40
    /// D6: the gesture is a double press.
    private nonisolated static let gesturePresses = 2
    /// Between the flagsChanged events of the gesture: four of them fit well inside its 400 ms window.
    private nonisolated static let gestureStepMs = 40.0
    /// A right ⌥ press: ⌥ with NX_DEVICERALTKEYMASK, the device bit of the right key (IOLLEvent.h).
    private nonisolated static let rightOptionDown = CGEventFlags(
        rawValue: CGEventFlags.maskAlternate.rawValue | UInt64(NX_DEVICERALTKEYMASK)
    )
    private static let returnKey = Keystroke(keyCode: UInt16(kVK_Return), shift: false, capsLock: false)
    private static let spaceKey = Keystroke(keyCode: UInt16(kVK_Space), shift: false, capsLock: false)
    private static let backspaceKey = Keystroke(keyCode: UInt16(kVK_Delete), shift: false, capsLock: false)
    /// A person's pause after the Backspaces: the app has erased before the first letter's caret
    /// question reads where the caret is.
    private static let personsPause = Duration.milliseconds(100)

    /// The summary's M: every typing case at every delay, every selection case and learned step once.
    static var total: Int {
        cases.count * perKeyDelaysMs.count + selectionCases.count + LearnedStep.allCases.count
    }

    /// Runs every case at every delay; true when all passed. `glossaryFile` is the self-test's own,
    /// the one `tap` appends learned words to; `menuState` and `menuChose` are the app's menu, through
    /// which the owner's list switch and the languages are set as he sets them.
    static func run(
        tap: TapController,
        glossaryFile: GlossaryFile,
        menuState: @MainActor () -> MenuState,
        menuChose: @MainActor (MenuEntry) -> Void,
        log: Logger
    ) async throws -> Bool {
        let original = InputSources.current()
        defer { restore(original, log: log) }
        let ownersPasteboard = (snapshot: PasteboardSnapshot(of: .general), changeCount: NSPasteboard.general.changeCount)
        defer { restore(ownersPasteboard.snapshot, ifChangedSince: ownersPasteboard.changeCount, log: log) }
        let bench = Bench()
        bench.window.orderFrontRegardless()
        var passed = 0
        var focusKept = true
        rounds: for delayMs in perKeyDelaysMs {
            try forgetLearned(in: glossaryFile, tap: tap)
            for (index, testCase) in cases.enumerated() {
                let number = index + 1
                guard let table = tap.layouts.first(where: { $0.id == testCase.layout }) else {
                    log.error("FAIL case=\(number) layout \(testCase.layout.rawValue, privacy: .public) is not enabled")
                    continue
                }
                var keys = testCase.typed.compactMap { table.keystroke(typing: $0) }
                guard keys.count == testCase.typed.count else {
                    log.error("FAIL case=\(number) \(table.id.rawValue, privacy: .public) has no key for some character of \(testCase.typed.debugDescription, privacy: .public)")
                    continue
                }
                if case .returnKey = testCase.ending { keys.append(returnKey) }
                bench.clear()
                do {
                    try InputSources.select(testCase.layout)
                } catch {
                    log.error("FAIL case=\(number) \(String(describing: error), privacy: .public)")
                    continue
                }
                try await Task.sleep(for: layoutSwitchSettle)
                guard try await takeFocus(testCase.target, on: bench) else {
                    log.error("FAIL case=\(number) the self-test window did not take the focus; stopping before typing anywhere else")
                    log.error("focus diagnostics \(bench.focusDiagnostics(testCase.target), privacy: .public)")
                    focusKept = false
                    break rounds
                }
                try await Task.sleep(for: focusSettle)
                guard bench.hasFocus(testCase.target) else {
                    log.error("FAIL case=\(number) the self-test window lost the focus; stopping before typing anywhere else")
                    focusKept = false
                    break rounds
                }
                if !testCase.shown.isEmpty { bench.show(testCase.shown, selectingAll: false, in: testCase.target) }
                let before = tap.metrics
                // I6: one menu choice flips the owner's list switch; it must reach the tap and the menu.
                let ownersListSwitch = menuState().skipListsAndTables
                if ownersListSwitch != testCase.skipsListsAndTables { menuChose(.skipListsAndTables(checked: ownersListSwitch)) }
                defer {
                    let shown = menuState().skipListsAndTables
                    if shown != ownersListSwitch { menuChose(.skipListsAndTables(checked: shown)) }
                }
                let switchLanded = tap.skipsListsAndTables == testCase.skipsListsAndTables
                    && menuState().skipListsAndTables == testCase.skipsListsAndTables
                // D15: the same with every line of «Языки».
                func tick(_ wanted: Set<Language>) {
                    for line in menuState().languages where line.checked != wanted.contains(line.language) { menuChose(.language(line)) }
                }
                func ticked() -> Set<Language> { Set(menuState().languages.filter(\.checked).map(\.language)) }
                let ownersLanguages = ticked()
                tick(testCase.languages)
                defer { tick(ownersLanguages) }
                let languagesLanded = Set(tap.languages) == testCase.languages && ticked() == testCase.languages
                if testCase.erases > 0 {
                    try await type(Array(repeating: backspaceKey, count: testCase.erases), delayMs: delayMs)
                    try await Task.sleep(for: personsPause)
                }
                try await type(keys, optionKeys: testCase.optionKeys, delayMs: delayMs)
                try await Task.sleep(for: typingSettle)
                if case .gestures(let count) = testCase.ending {
                    for _ in 0..<count {
                        guard bench.hasFocus(testCase.target) else {
                            log.error("FAIL case=\(number) the self-test window lost the focus; stopping before the gesture")
                            focusKept = false
                            break rounds
                        }
                        try await doubleRightOption()
                        try await Task.sleep(for: typingSettle)
                    }
                }
                let actual = bench.text(testCase.target)
                let layoutAfter = InputSources.currentID()
                let after = tap.metrics
                let correctionsRose = after.corrections - before.corrections
                let listFocusWordsRose = after.listFocusWords - before.listFocusWords
                let countsOK = testCase.expectedCounts.map {
                    correctionsRose == $0.corrections && (listFocusWordsRose > 0) == $0.listFocusWordsRise
                } ?? true
                let ok = actual == testCase.expected && (testCase.expectedLayout.map { $0 == layoutAfter } ?? true) && countsOK
                    && switchLanded && languagesLanded
                if ok { passed += 1 }
                log.notice("""
                    \(ok ? "PASS" : "FAIL", privacy: .public) case=\(number) delayMs=\(delayMs) \
                    start=\(testCase.layout.rawValue, privacy: .public) \
                    expected=\(testCase.expected.debugDescription, privacy: .public) \
                    actual=\(reported(actual, expected: testCase.expected), privacy: .public) \
                    expectedLayout=\(testCase.expectedLayout?.rawValue ?? "any", privacy: .public) \
                    layoutAfter=\(layoutAfter?.rawValue ?? "none", privacy: .public) \
                    correctionsRose=\(correctionsRose) listFocusWordsRose=\(listFocusWordsRose) \
                    caretAtFieldStartRose=\(after.caretAtFieldStart - before.caretAtFieldStart) \
                    listSwitchLanded=\(switchLanded) languagesLanded=\(languagesLanded)
                    """)
            }
        }
        if focusKept {
            for (offset, selectionCase) in selectionCases.enumerated() {
                let number = cases.count + offset + 1
                guard let ok = try await runSelection(selectionCase, number: number, tap: tap, bench: bench, log: log) else {
                    focusKept = false
                    break
                }
                if ok { passed += 1 }
            }
        }
        if focusKept {
            passed += try await runLearned(firstNumber: cases.count + selectionCases.count + 1, tap: tap,
                                           glossaryFile: glossaryFile, bench: bench, log: log)
        }
        log.notice("selftest summary passed=\(passed)/\(total)")
        bench.window.close()
        return passed == total
    }

    /// One selection case (D6 step 4): whether it passed; nil when the window lost the focus and
    /// the self-test must stop before the gesture acts on another app's selection.
    private static func runSelection(
        _ testCase: SelectionCase,
        number: Int,
        tap: TapController,
        bench: Bench,
        log: Logger
    ) async throws -> Bool? {
        bench.clear()
        do {
            try InputSources.select(abc)
        } catch {
            log.error("FAIL case=\(number) \(String(describing: error), privacy: .public)")
            return false
        }
        try await Task.sleep(for: layoutSwitchSettle)
        guard try await takeFocus(testCase.target, on: bench) else {
            log.error("FAIL case=\(number) the self-test window did not take the focus; stopping before the gesture")
            return nil
        }
        try await Task.sleep(for: focusSettle)
        bench.show(testCase.text, selectingAll: testCase.selectsAll, in: testCase.target)
        let pasteboard = NSPasteboard.general
        if testCase.viaClipboard { writeMarker(to: pasteboard) }
        let markerChangeCount = pasteboard.changeCount
        let ownersFallback = tap.selection.clipboardFallbackEnabled
        tap.selection.forcesClipboard = testCase.viaClipboard
        tap.selection.clipboardFallbackEnabled = testCase.clipboardFallback
        defer {
            tap.selection.forcesClipboard = false
            tap.selection.clipboardFallbackEnabled = ownersFallback
        }
        guard bench.hasFocus(testCase.target) else {
            log.error("FAIL case=\(number) the self-test window lost the focus; stopping before the gesture")
            return nil
        }
        let before = tap.selection.metrics
        try await doubleRightOption()
        let settled = try await waitForSelectionOutcome(after: before.outcomes, tap: tap)
        try await Task.sleep(for: typingSettle)
        let after = tap.selection.metrics
        let rose = testCase.outcomes.reduce(0) { $0 + after[keyPath: $1] - before[keyPath: $1] }
        let pasteboardOK = switch testCase.pasteboard {
        case .notInvolved:
            true
        case .markerRestored:
            pasteboard.string(forType: .string) == pasteboardMarker
        case .markerUntouched:
            pasteboard.changeCount == markerChangeCount && pasteboard.string(forType: .string) == pasteboardMarker
        }
        let actual = bench.text(testCase.target)
        let layoutAfter = InputSources.currentID()
        let ok = settled && after.outcomes - before.outcomes == 1 && rose == 1 && pasteboardOK
            && actual == testCase.expected && layoutAfter == testCase.expectedLayout
        log.notice("""
            \(ok ? "PASS" : "FAIL", privacy: .public) case=\(number) selection \
            viaClipboard=\(testCase.viaClipboard) clipboardFallback=\(testCase.clipboardFallback) \
            selectsAll=\(testCase.selectsAll) \
            expected=\(testCase.expected.debugDescription, privacy: .public) \
            actual=\(reported(actual, expected: testCase.expected), privacy: .public) \
            expectedLayout=\(testCase.expectedLayout.rawValue, privacy: .public) \
            layoutAfter=\(layoutAfter?.rawValue ?? "none", privacy: .public) \
            settled=\(settled) expectedOutcomeRose=\(rose) pasteboardOK=\(pasteboardOK) \
            \(after.description, privacy: .public)
            """)
        return ok
    }

    /// The learned-conversion steps (P15, D4) on a fresh glossary: tap, session, the count in the
    /// self-test's own file, engine and Decider. How many passed; the rest is skipped, logged, once
    /// the window lost the focus before keys or a gesture. Logs its fixed words, the window only
    /// through `reported`, and counts and flags of the file, never the file.
    private static func runLearned(
        firstNumber: Int,
        tap: TapController,
        glossaryFile: GlossaryFile,
        bench: Bench,
        log: Logger
    ) async throws -> Int {
        try forgetLearned(in: glossaryFile, tap: tap)
        guard let table = tap.layouts.first(where: { $0.id == russian }) else {
            log.error("FAIL case=\(firstNumber) learned: layout \(russian.rawValue, privacy: .public) is not enabled")
            return 0
        }
        let word = learnedTyped.compactMap { table.keystroke(typing: $0) }
        let capitalised = learnedCapitalised.compactMap { table.keystroke(typing: $0) }
        guard word.count == learnedTyped.count, capitalised.count == learnedCapitalised.count else {
            log.error("FAIL case=\(firstNumber) learned: \(russian.rawValue, privacy: .public) has no key for some character")
            return 0
        }

        /// RussianWin selected, so the word's keys type it as the owner did.
        func selectRussian() async throws {
            try InputSources.select(russian)
            try await Task.sleep(for: layoutSwitchSettle)
        }
        /// An empty text view in RussianWin, the focus in it; false when the focus did not come.
        func prepare() async throws -> Bool {
            bench.clear()
            try await selectRussian()
            guard try await takeFocus(.textView, on: bench) else { return false }
            try await Task.sleep(for: focusSettle)
            return bench.hasFocus(.textView)
        }
        func typeAndSettle(_ keys: [Keystroke]) async throws {
            try await type(keys, delayMs: typistsPaceMs)
            try await Task.sleep(for: typingSettle)
        }
        /// The gesture, never with the focus elsewhere; false when the window lost it.
        func gesture() async throws -> Bool {
            guard bench.hasFocus(.textView) else { return false }
            try await doubleRightOption()
            try await Task.sleep(for: typingSettle)
            return true
        }
        func pairCount() throws -> Int {
            try glossaryFile.loadConversions().count(of: learnedTyped)
        }
        /// Logs and answers one step: the window, the layout and the file as the step expects them.
        func check(_ step: LearnedStep, _ number: Int, expected: String, layout expectedLayout: LayoutID,
                   count expectedCount: Int, rule expectedRule: Bool, also: Bool = true) throws -> Bool {
            let actual = bench.text(.textView)
            let layoutAfter = InputSources.currentID()
            let learned = try glossaryFile.loadConversions()
            let count = learned.count(of: learnedTyped)
            let isRule = learned.rule(for: learnedTyped) == learnedConverted
            let capitalisedCount = learned.count(of: learnedCapitalised)
            let ok = actual == expected && layoutAfter == expectedLayout && count == expectedCount && isRule == expectedRule
                && capitalisedCount == 0 && also
            log.notice("""
                \(ok ? "PASS" : "FAIL", privacy: .public) case=\(number) learned=\(String(describing: step), privacy: .public) \
                expected=\(expected.debugDescription, privacy: .public) \
                actual=\(reported(actual, expected: expected), privacy: .public) \
                expectedLayout=\(expectedLayout.rawValue, privacy: .public) \
                layoutAfter=\(layoutAfter?.rawValue ?? "none", privacy: .public) \
                count=\(count) expectedCount=\(expectedCount) rule=\(isRule) capitalisedCount=\(capitalisedCount) also=\(also)
                """)
            return ok
        }

        var passed = 0
        for (offset, step) in LearnedStep.allCases.enumerated() {
            let number = firstNumber + offset
            guard try await prepare() else {
                log.error("FAIL case=\(number) the self-test window did not take the focus; stopping before typing anywhere else")
                return passed
            }
            let ok: Bool
            switch step {
            case .counted:
                try await typeAndSettle(word)
                guard try await gesture() else { return stopped(number, passed: passed, log: log) }
                try await typeAndSettle([spaceKey])
                ok = try check(step, number, expected: learnedConverted + " ", layout: abc, count: 1, rule: false)
            case .takenBack:
                let before = try pairCount()
                try await typeAndSettle(word)
                guard try await gesture(), try await gesture() else { return stopped(number, passed: passed, log: log) }
                try await typeAndSettle([spaceKey])
                ok = try check(step, number, expected: learnedTyped + " ", layout: russian, count: before, rule: false)
            case .solidified:
                // Each manual conversion left standing counts one more, up to the rule.
                var count = try pairCount()
                var roseByOne = true
                while roseByOne && count < LearnedConversions.solidifyCount {
                    try await selectRussian()
                    try await typeAndSettle(word)
                    guard try await gesture() else { return stopped(number, passed: passed, log: log) }
                    try await typeAndSettle([spaceKey])
                    let next = try pairCount()
                    roseByOne = next == count + 1
                    count = next
                }
                // The last conversion switched to ABC: the word is typed again on RussianWin, alone.
                guard try await prepare() else { return stopped(number, passed: passed, log: log) }
                try await typeAndSettle(word + [spaceKey])
                ok = try check(step, number, expected: learnedConverted + " ", layout: russian,
                               count: LearnedConversions.solidifyCount, rule: true, also: roseByOne)
            case .otherCase:
                try await typeAndSettle(capitalised + [spaceKey])
                ok = try check(step, number, expected: learnedCapitalised + " ", layout: russian,
                               count: LearnedConversions.solidifyCount, rule: true)
            case .forgotten:
                try await typeAndSettle(word + [spaceKey])
                let convertedByTheRule = bench.text(.textView) == learnedConverted + " "
                guard try await gesture() else { return stopped(number, passed: passed, log: log) }
                try await typeAndSettle(word + [spaceKey])
                ok = try check(step, number, expected: learnedTyped + " " + learnedTyped + " ", layout: russian,
                               count: 0, rule: false, also: convertedByTheRule)
            }
            if ok { passed += 1 }
        }
        return passed
    }

    /// The window lost the focus before a gesture or keys: logged, and the steps stop with what passed.
    private static func stopped(_ number: Int, passed: Int, log: Logger) -> Int {
        log.error("FAIL case=\(number) the self-test window lost the focus; stopping before typing anywhere else")
        return passed
    }

    /// What a report line shows of the window's `actual` text (I1): the text only when it is the
    /// `expected` phrase the self-test typed; otherwise its length in characters and the index of
    /// its first character that differs, so no key the owner typed meanwhile reaches the log.
    nonisolated static func reported(_ actual: String, expected: String) -> String {
        guard actual != expected else { return actual.debugDescription }
        let firstDifference = zip(actual, expected).prefix { $0 == $1 }.count
        return "<differs length=\(actual.count) firstDifference=\(firstDifference)>"
    }

    /// A round starts with nothing learned (D6): the self-test's glossary file holds its header
    /// again, and the tap's owner glossary is what that file holds.
    private static func forgetLearned(in glossaryFile: GlossaryFile, tap: TapController) throws {
        precondition(glossaryFile.url.deletingLastPathComponent().lastPathComponent.hasPrefix(EngineSetup.selfTestFolderPrefix),
                     "the self-test rewrites only its own glossary file, never the owner's")
        try EngineSetup.ownerGlossaryHeader.write(to: glossaryFile.url, atomically: true, encoding: .utf8)
        tap.replaceOwnerGlossary(with: try glossaryFile.load(creatingWith: EngineSetup.ownerGlossaryHeader),
                                 learned: try glossaryFile.loadConversions())
    }

    /// True once the service counted an outcome beyond `count`.
    private static func waitForSelectionOutcome(after count: Int, tap: TapController) async throws -> Bool {
        for _ in 0..<selectionPolls {
            if tap.selection.metrics.outcomes > count { return true }
            try await Task.sleep(for: focusPollInterval)
        }
        return tap.selection.metrics.outcomes > count
    }

    /// The marker as the only item, marked private so clipboard managers skip it (I7.3).
    private static func writeMarker(to pasteboard: NSPasteboard) {
        pasteboard.clearContents()
        pasteboard.writeObjects([privateItem(pasteboardMarker)])
    }

    /// The owner's pasteboard as it was before the self-test; untouched when nothing changed it.
    private static func restore(_ snapshot: PasteboardSnapshot, ifChangedSince changeCount: Int, log: Logger) {
        guard NSPasteboard.general.changeCount != changeCount else { return }
        do {
            try snapshot.restore(to: .general)
            log.notice("pasteboard restored")
        } catch {
            log.error("pasteboard not restored: \(String(describing: error), privacy: .public)")
        }
    }

    /// Clicks the target and waits for the focus: since macOS 14 activation alone does not take it
    /// from the active app (pitfalls K12), a click does.
    private static func takeFocus(_ target: Target, on bench: Bench) async throws -> Bool {
        bench.window.orderFrontRegardless()
        guard let point = bench.clickPoint(target) else { return false }
        for type in [CGEventType.leftMouseDown, .leftMouseUp] {
            CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left)?
                .post(tap: .cghidEventTap)
        }
        for _ in 0..<focusPolls {
            if bench.hasFocus(target) { return true }
            // The first click on an inactive app's window only activates it and never reaches the
            // view; once our window is key, the target is ours to hand the focus to.
            if NSApp.isActive, bench.window.isKeyWindow { bench.focus(target) }
            try await Task.sleep(for: focusPollInterval)
        }
        return bench.hasFocus(target)
    }

    private static func restore(_ source: TISInputSource?, log: Logger) {
        guard let source else { return }
        do {
            try InputSources.select(source)
            log.notice("input source restored")
        } catch {
            log.error("input source not restored: \(String(describing: error), privacy: .public)")
        }
    }

    /// Posts untagged key down/up pairs on a background thread, `delayMs` apart, so the main run
    /// loop keeps serving the tap while the keys arrive.
    private nonisolated static func type(_ keys: [Keystroke], optionKeys: Set<Int> = [], delayMs: Int) async throws {
        try await post { source in
            for (index, key) in keys.enumerated() {
                // Key down, then key up.
                for isDown in [true, false] {
                    let event = try keyEvent(source, key.keyCode, isDown)
                    event.flags = key.shift ? .maskShift : []
                    if optionKeys.contains(index) { event.flags.insert(.maskAlternate) }
                    event.setIntegerValueField(.eventSourceUserData, value: EventTag.untagged)
                    event.post(tap: .cghidEventTap)
                }
                if delayMs > 0 { Thread.sleep(forTimeInterval: Double(delayMs) / millisecondsPerSecond) }
            }
        }
    }

    /// D6: two presses of the right ⌥, as flagsChanged events with the right key's device bit.
    private nonisolated static func doubleRightOption() async throws {
        try await post { source in
            for _ in 0..<gesturePresses {
                for flags in [rightOptionDown, []] {
                    let event = try keyEvent(source, CGKeyCode(kVK_RightOption), !flags.isEmpty)
                    event.type = .flagsChanged
                    event.flags = flags
                    event.setIntegerValueField(.eventSourceUserData, value: EventTag.untagged)
                    event.post(tap: .cghidEventTap)
                    Thread.sleep(forTimeInterval: gestureStepMs / millisecondsPerSecond)
                }
            }
        }
    }

    /// Runs `body` on a background thread with an event source; throws what it threw, or when the
    /// system gives no source: the self-test stops, logged, instead of trapping.
    private nonisolated static func post(_ body: @escaping @Sendable (CGEventSource) throws -> Void) async throws {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInteractive).async {
                guard let source = CGEventSource(stateID: .hidSystemState) else {
                    done.resume(throwing: SelfTestError.noEventSource)
                    return
                }
                done.resume(with: Result { try body(source) })
            }
        }
    }

    private nonisolated static func keyEvent(_ source: CGEventSource, _ keyCode: CGKeyCode, _ isDown: Bool) throws -> CGEvent {
        guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else {
            throw SelfTestError.noKeyEvent(keyCode)
        }
        return event
    }
}

/// Why the self-test cannot type.
private enum SelfTestError: Error, CustomStringConvertible {
    case noEventSource
    case noKeyEvent(CGKeyCode)

    var description: String {
        switch self {
        case .noEventSource:
            "CGEventSource(stateID: .hidSystemState) returned nil; the self-test cannot type"
        case let .noKeyEvent(keyCode):
            "CGEvent(keyboardEventSource:) returned nil for key \(keyCode)"
        }
    }
}

/// Where a self-test case types.
private enum SelfTestTarget {
    case textView
    case readOnlyTextView
    case passwordField
    /// A list of rows, as a mail list is (I6).
    case table
}

/// nspasteboard.org: clipboard managers neither record nor show an item carrying these types
/// (I7.3); everything the self-test writes to the owner's pasteboard carries both.
private let privatePasteboardMarks = [
    NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
    NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
]

/// `text` as a pasteboard item carrying the private marks.
@MainActor
private func privateItem(_ text: String) -> NSPasteboardItem {
    let item = NSPasteboardItem()
    item.setString(text, forType: .string)
    for mark in privatePasteboardMarks { item.setData(Data(), forType: mark) }
    return item
}

/// A menu-bar app has no Edit menu to turn ⌘C into a copy, so the self-test's text view copies on
/// ⌘C itself, as an editor does: only a selection, and as a private item (I7.3).
private final class BenchTextView: NSTextView {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.contains(.command), event.keyCode == UInt16(kVK_ANSI_C),
              window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
        let range = selectedRange()
        if range.length > 0 {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.writeObjects([privateItem((string as NSString).substring(with: range))])
        }
        return true
    }
}

/// The rows of the self-test's table: fixed test data, never typed.
@MainActor
private final class BenchRows: NSObject, NSTableViewDataSource {
    static let column = NSUserInterfaceItemIdentifier("row")
    private static let titles = ["Входящие", "Отправленные", "Черновики"]

    func numberOfRows(in tableView: NSTableView) -> Int {
        Self.titles.count
    }

    func tableView(_ tableView: NSTableView, objectValueFor tableColumn: NSTableColumn?, row: Int) -> Any? {
        Self.titles[row]
    }
}

/// The self-test's window: a text view, a read-only text view, a table and a password field.
@MainActor
private final class Bench {
    /// The text view keeps the 152 points above the other three it had before the table came.
    private static let windowSize = NSSize(width: 480, height: 344)
    private static let passwordFieldHeight: CGFloat = 24
    /// Room for the table's three rows.
    private static let tableHeight: CGFloat = 72
    /// Two lines of the read-only text view: room for one selected phrase.
    private static let readOnlyTextHeight: CGFloat = 48
    private static let margin: CGFloat = 12
    private static let title = "KeyChang self-test — не трогайте клавиатуру и мышь"

    let window: NSWindow
    private let textView: BenchTextView
    /// Selectable, not editable, like a web page's text (D6 step 4: nothing may be typed into it).
    private let readOnlyTextView: NSTextView
    /// Rows a letter selects, as in a mail list (I6).
    private let table: NSTableView
    /// The table holds its data source weakly.
    private let rows = BenchRows()
    private let passwordField: NSSecureTextField

    init() {
        let size = Self.windowSize
        let fieldWidth = size.width - 2 * Self.margin
        passwordField = NSSecureTextField(frame: NSRect(x: Self.margin, y: Self.margin, width: fieldWidth, height: Self.passwordFieldHeight))
        let tableBottom = 2 * Self.margin + Self.passwordFieldHeight
        table = NSTableView(frame: NSRect(x: Self.margin, y: tableBottom, width: fieldWidth, height: Self.tableHeight))
        table.addTableColumn(NSTableColumn(identifier: BenchRows.column))
        table.headerView = nil
        table.dataSource = rows
        let readOnlyBottom = tableBottom + Self.tableHeight + Self.margin
        readOnlyTextView = NSTextView(frame: NSRect(x: Self.margin, y: readOnlyBottom, width: fieldWidth, height: Self.readOnlyTextHeight))
        readOnlyTextView.isEditable = false
        readOnlyTextView.isSelectable = true
        readOnlyTextView.isRichText = false
        let textBottom = readOnlyBottom + Self.readOnlyTextHeight + Self.margin
        textView = BenchTextView(frame: NSRect(x: 0, y: textBottom, width: size.width, height: size.height - textBottom))
        textView.isRichText = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        let content = NSView(frame: NSRect(origin: .zero, size: size))
        content.addSubview(textView)
        content.addSubview(readOnlyTextView)
        content.addSubview(table)
        content.addSubview(passwordField)
        window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.title = Self.title
        // Above every ordinary window, so the click lands on it.
        window.level = .floating
        // On whatever Space is current, a full-screen one included: otherwise the window opens on
        // another Space and the self-click lands in the owner's full-screen app.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.contentView = content
        window.center()
    }

    /// Why the focus was not taken: who is frontmost, where the click went, where the window is.
    /// No typed text: only names, flags and geometry.
    func focusDiagnostics(_ target: SelfTestTarget) -> String {
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier ?? "none"
        let responder = window.firstResponder.map { String(describing: type(of: $0)) } ?? "none"
        let click = clickPoint(target).map { "\($0.x),\($0.y)" } ?? "none"
        return "frontmost=\(frontmost) active=\(NSApp.isActive) key=\(window.isKeyWindow) "
            + "visible=\(window.isVisible) onActiveSpace=\(window.isOnActiveSpace) "
            + "firstResponder=\(responder) click=\(click) frame=\(window.frame)"
    }

    /// Ends any editing and empties every field.
    func clear() {
        window.makeFirstResponder(nil)
        textView.string = ""
        readOnlyTextView.string = ""
        passwordField.stringValue = ""
    }

    /// The target text view holds `text` with all of it selected, or with the caret at its end.
    func show(_ text: String, selectingAll: Bool, in target: SelfTestTarget) {
        guard let view = view(target) as? NSTextView else {
            preconditionFailure("only a text view shows a selection; \(target) is none")
        }
        view.string = text
        let length = (text as NSString).length
        view.setSelectedRange(NSRange(location: selectingAll ? 0 : length, length: selectingAll ? length : 0))
    }

    /// Makes the target the first responder of our own, already key, window.
    func focus(_ target: SelfTestTarget) {
        window.makeFirstResponder(view(target))
    }

    func hasFocus(_ target: SelfTestTarget) -> Bool {
        guard NSApp.isActive, window.isKeyWindow else { return false }
        switch target {
        case .textView, .readOnlyTextView, .table:
            return window.firstResponder === view(target)
        case .passwordField:
            guard let editor = passwordField.currentEditor() else { return false }
            return window.firstResponder === editor
        }
    }

    func text(_ target: SelfTestTarget) -> String {
        switch target {
        case .textView:
            textView.string
        case .readOnlyTextView:
            readOnlyTextView.string
        case .passwordField:
            passwordField.currentEditor()?.string ?? passwordField.stringValue
        case .table:
            // No text to read: its cases check the tap's counts.
            ""
        }
    }

    private func view(_ target: SelfTestTarget) -> NSView {
        switch target {
        case .textView: textView
        case .readOnlyTextView: readOnlyTextView
        case .passwordField: passwordField
        case .table: table
        }
    }

    /// The target's centre in CG global coordinates, which run down from the top of the primary
    /// screen, where Cocoa's run up from its bottom.
    func clickPoint(_ target: SelfTestTarget) -> CGPoint? {
        let view = view(target)
        guard let primary = NSScreen.screens.first else { return nil }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        return CGPoint(x: frame.midX, y: primary.frame.maxY - frame.midY)
    }
}
