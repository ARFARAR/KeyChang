import AppKit
import Carbon
import CoreGraphics
import KeyChangCore
import os

/// C entry point of the event tap. Its run-loop source sits on the main run loop, so the callback
/// runs on the main thread.
private func tapCallback(
    proxy: CGEventTapProxy,
    type: CGEventType,
    event: CGEvent,
    userInfo: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let userInfo else { return Unmanaged.passUnretained(event) }
    let controller = Unmanaged<TapController>.fromOpaque(userInfo).takeUnretainedValue()
    // Not Sendable, but it never leaves the main thread it arrived on.
    nonisolated(unsafe) let event = event
    let verdict = MainActor.assumeIsolated { controller.handle(type, event) }
    return verdict == .pass ? Unmanaged.passUnretained(event) : nil
}

/// The event tap of architecture D2 and everything around the session (P8): it turns the tap's
/// events and the system's notifications into `SessionEvent`s and performs the session's
/// `Effect`s — posted events (D5, I5), layout switches, the glossary, the icon. The callback never
/// traps: whatever it cannot read, it logs and lets pass. Logs counts and timings, never text (I1).
@MainActor
public final class TapController {
    /// architecture "Параметры": longer than input latency, shorter than a noticeable pause; the
    /// S2 sentinels came back within 1.5–6.4 ms (F11).
    private static let correctionDeadline = DispatchTimeInterval.milliseconds(300)
    /// architecture "Параметры": the usual double-press interval; P11 may tune it.
    private static let gestureWindow = Duration.milliseconds(400)
    /// One poll a second sees an app turning Secure Input on (the spike's interval, S1).
    private static let secureInputPollInterval: TimeInterval = 1
    /// Seconds one AX query may take (the spike's value). One event asks up to five in a row — the
    /// focus, its subrole and role, then, at the first letter of a word a Backspace made partial, the
    /// focus and its selected range — so up to 1.25 s. When the system disables a slow tap was not
    /// measured; a tap it disables is enabled again (`restart`).
    private static let focusQueryTimeout: Float = 0.25
    /// The most UniChars read from one key event: UnicodeUtilities.h's limit for one translated key.
    private static let maxEventTextLength = 255
    /// Stands for an input source the system does not name.
    private static let unnamedLayout = LayoutID("unnamed")
    /// Timings in the log: 0.01 ms is far below the deadline.
    private static let timingFractionDigits = 2
    /// The tap's run-loop source is the only one KeyChang adds: its order among sources is moot.
    private static let runLoopSourceOrder: CFIndex = 0

    public private(set) var metrics = TapMetrics()
    /// Whether the last letter's event carried another layout's text (`noteLetters`).
    private var lettersOfAnotherLayout = false
    /// D6 step 4; the self-test reads its counts and forces its clipboard path.
    public let selection: SelectionService
    /// Whether Secure Input was on at the last poll (Q3): no key reaches the tap then.
    public private(set) var secureInputOn = IsSecureEventInputEnabled()
    /// Told every time `secureInputOn` changes.
    public var secureInputChanged: (@MainActor (Bool) -> Void)?
    /// The owner's switch (I6): where the focus is a list or a table, nothing is kept or typed. His
    /// setting comes at init, so no start misses it; the menu sets it while the tap runs.
    public var skipsListsAndTables: Bool
    /// Told once the system disabled the tap and the process no longer holds the Accessibility
    /// grant: the controller has stopped itself. Delivered on the next turn of the main queue, after
    /// the tap callback returned, so the controller may be dropped there.
    public var grantLost: (@MainActor () -> Void)?

    private var engine: WordEngine
    /// Built at its first use, as its focus question reaches this controller (I6); built again by
    /// every rebuild.
    private lazy var session = makeSession()
    /// Raised by every rebuild: a deadline armed by an older session never reaches the new one,
    /// whose correction ids start over.
    private var generation = 0
    private let glossaryFile: GlossaryFile
    private let onIndicate: @MainActor () -> Void
    private let log: Logger
    private let factory: EventFactory
    private let focusedField: FocusedField
    private let offLimitsFocus: OffLimitsFocus
    /// The session's last focus question (I6): its answer and what AX read, nil when Secure Input
    /// answered. Asked at a word's first letter (or the Backspace that brought it back), it names
    /// that word's focus at its boundary: the decide line logs its role, a list its own line.
    private var lastFocus: (offLimits: Bool, kind: FocusedField.Kind?) = (false, nil)
    private let gesture = GestureDetector(window: TapController.gestureWindow)
    private var tap: CFMachPort?
    private var tapSource: CFRunLoopSource?
    private var secureInputPoll: Timer?
    /// Set by `stop()`: from then on nothing reaches the session and nothing is posted.
    private var stopped = false
    private var paused = false
    /// The correction in flight: posted just before its events, and from when to when its icon
    /// flash (and sound) ran — nil for one that indicates nothing, an undo (P11).
    private var inFlight: (id: CorrectionID, posted: ContinuousClock.Instant, indicated: Range<ContinuousClock.Instant>?)?
    /// The layout KeyChang itself selected last: its notification is no manual switch.
    private var ownSwitch: LayoutID?
    /// The app-switch notification's registration, until `stop()` removes it.
    private var appSwitchObserver: NSObjectProtocol?
    /// Keeps the layout notifications' registrations alive until `stop()` removes them.
    private var observers: [DistributedObserver] = []

    /// Why a controller cannot be built.
    public enum SetupError: Error, CustomStringConvertible {
        /// The system gave no event source: no correction could be posted.
        case noEventSource
        /// The AX messaging timeout could not be set: one AX query could stall the tap.
        case messagingTimeoutNotSet(AXError)

        public var description: String {
            switch self {
            case .noEventSource:
                "CGEventSource(stateID: .hidSystemState) returned nil: KeyChang cannot post its corrections"
            case let .messagingTimeoutNotSet(status):
                "AXUIElementSetMessagingTimeout failed with AXError \(status.rawValue): an AX query could stall the tap"
            }
        }
    }

    /// `onIndicate` runs on every automatic correction and gesture conversion and after a converted
    /// selection (D7); an undo does not indicate. `skipsListsAndTables`: the owner's switch.
    /// Nothing happens before `start()`. Throws `SetupError` when the system gives no event source
    /// or the AX timeout cannot be set.
    public init(
        engine: WordEngine,
        glossaryFile: GlossaryFile,
        subsystem: String,
        skipsListsAndTables: Bool,
        onIndicate: @escaping @MainActor () -> Void
    ) throws {
        guard let source = CGEventSource(stateID: .hidSystemState) else { throw SetupError.noEventSource }
        let focus = try FocusedField(timeout: Self.focusQueryTimeout)
        let log = Logger(subsystem: subsystem, category: "tap")
        self.engine = engine
        self.glossaryFile = glossaryFile
        self.skipsListsAndTables = skipsListsAndTables
        self.onIndicate = onIndicate
        self.log = log
        factory = EventFactory(source: source)
        focusedField = focus
        offLimitsFocus = OffLimitsFocus(secureInput: { IsSecureEventInputEnabled() }, kind: { focus.kind() })
        selection = SelectionService(factory: factory, subsystem: subsystem)
    }

    /// The layouts the session works with now.
    public var layouts: [any LayoutTable] {
        engine.layouts
    }

    /// Installs the active tap at the head of the session's event stream and starts watching the
    /// system; false when the system refuses the tap, or when the controller was stopped: a stopped
    /// controller is not started again, a new one is built. The tap holds this controller
    /// unretained: keep it alive until `stop()`.
    public func start() -> Bool {
        guard !stopped else {
            log.error("a stopped tap controller is not started again")
            return false
        }
        let types: [CGEventType] = [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        let mask = types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            callback: tapCallback,
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else {
            log.error("tapCreate returned nil: no active session tap")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, port, Self.runLoopSourceOrder)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port
        tapSource = source
        watchTheSystem()
        log.notice("""
            tap started layouts=\(self.engine.layouts.count) languages=\(self.languageCodes, privacy: .public) \
            secureInput=\(self.secureInputOn)
            """)
        return true
    }

    /// Stops for good, idempotently: the correction in flight is released first (its held keys
    /// leave, I5), then the tap is disabled, its port invalidated and its run-loop source removed,
    /// the Secure Input poll and the notifications stopped. From then on the controller receives and
    /// posts nothing, a selection conversion still running included.
    public func stop() {
        guard !stopped else { return }
        releaseInFlight()
        stopped = true
        selection.stop()
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), tapSource, .commonModes) }
        tap = nil
        tapSource = nil
        secureInputPoll?.invalidate()
        secureInputPoll = nil
        if let appSwitchObserver { NSWorkspace.shared.notificationCenter.removeObserver(appSwitchObserver) }
        appSwitchObserver = nil
        for observer in observers { DistributedNotificationCenter.default().removeObserver(observer) }
        observers = []
        log.notice("tap stopped")
    }

    /// D7 «Выключить» (true) / «Включить» (false).
    public func setPaused(_ paused: Bool) {
        self.paused = paused
        deliver(.paused(paused))
    }

    /// D4: the owner edited his file; `ownerGlossary` and `learned` — what his file holds — replace
    /// his terms and his conversions (P15) at once, and the shipped and PATH terms stay.
    public func replaceOwnerGlossary(with ownerGlossary: Glossary, learned: LearnedConversions) {
        engine.replaceOwnerGlossary(with: ownerGlossary)
        engine.replaceLearned(with: learned)
        metrics.glossaryReloads += 1
        log.notice("glossary replaced glossaryReloads=\(self.metrics.glossaryReloads)")
    }

    /// D15: the owner's choice of languages, from the next decision on. The session is not told: a
    /// correction in flight and the word being typed go on.
    public func use(languages: Set<Language>) {
        engine.use(languages: languages)
        log.notice("languages chosen languages=\(self.languageCodes, privacy: .public)")
    }

    /// The languages the engine decides in now (D15).
    public var languages: [Language] {
        engine.languages
    }

    /// The language of every list at hand, and whether an enabled layout types it (D15).
    public var listedLanguages: [(language: Language, available: Bool)] {
        engine.listedLanguages
    }

    /// Whether the languages in use leave anything to convert between (D15).
    public var corrects: Bool {
        engine.corrects
    }

    public func logMetrics() {
        log.notice("metrics \(self.metrics.description, privacy: .public) \(self.selection.metrics.description, privacy: .public)")
    }

    // MARK: The tap's events

    fileprivate func handle(_ type: CGEventType, _ event: CGEvent) -> Verdict {
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            restart(after: type)
            return .pass
        case .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown:
            break
        default:
            log.error("unexpected event type \(type.rawValue) passed through")
            return .pass
        }
        let tag = event.getIntegerValueField(.eventSourceUserData)
        // I2: our own events are never the user's input.
        if tag == EventTag.injected { return .pass }
        if let id = EventTag.correctionID(ofSentinel: tag) { return deliver(.sentinel(id)) }
        switch type {
        case .keyDown:
            return keyDown(event)
        case .flagsChanged:
            flagsChanged(event)
            return .pass
        default:
            gesture.otherInput()
            return deliver(.reset(.mouseDown))
        }
    }

    private func keyDown(_ event: CGEvent) -> Verdict {
        gesture.otherInput()
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard let keyCode = UInt16(exactly: code) else {
            log.error("keyDown with key code \(code) out of range passed through")
            return .pass
        }
        let flags = event.flags
        let current = InputSources.currentID() ?? Self.unnamedLayout
        guard let layout = engine.layouts.first(where: { $0.id == current }) else {
            return deliverKey(RawKey(keyCode: keyCode, flags: flags.rawValue), Self.meaning(keyCode, flags, inUnknown: current))
        }
        // D12: the layout is the reported one; the event's text tells a program's insertion from a key.
        let stroke = KeyClassifier.keystroke(keyCode, flags)
        let reading = KeyClassifier.reading(Self.text(of: event), of: stroke, reported: layout, among: engine.layouts)
        let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
        let meaning = KeyClassifier.meaning(
            keyCode: keyCode, flags: flags, layout: layout, text: reading.text, isRepeat: isRepeat
        )
        if case .letter = meaning { noteLetters(ofAnotherLayout: reading.ofAnotherLayout) }
        let isForeign = KeyClassifier.isForeign(reading.text, on: stroke, in: layout)
        if isForeign { metrics.foreignTexts += 1 }
        // Held during a correction, a foreign text is replayed as it came, not as its key types (I5).
        return deliverKey(RawKey(keyCode: keyCode, flags: flags.rawValue, text: isForeign ? reading.text : nil), meaning)
    }

    /// K39: whether the events' letters and the reported layout agree, logged when that changes.
    private func noteLetters(ofAnotherLayout: Bool) {
        if ofAnotherLayout { metrics.textsOfAnotherLayout += 1 }
        guard ofAnotherLayout != lettersOfAnotherLayout else { return }
        lettersOfAnotherLayout = ofAnotherLayout
        log.notice("events carry another layout's letters: \(ofAnotherLayout) textsOfAnotherLayout=\(self.metrics.textsOfAnotherLayout)")
    }

    /// What the event typed (D12), for the session alone, never logged (I1). Nil with ⌥: the tables
    /// know nothing of it, so its text would name a wrong layout (RussianWin's ⌥X types ABC's "x").
    static func text(of event: CGEvent) -> String? {
        guard !event.flags.contains(.maskAlternate) else { return nil }
        var length = 0
        var units = [UniChar](repeating: 0, count: maxEventTextLength)
        event.keyboardGetUnicodeString(maxStringLength: units.count, actualStringLength: &length, unicodeString: &units)
        return KeyClassifier.typedText(Array(units.prefix(length)))
    }

    /// P11: a boundary the session settles without the Decider shows in the log — after no letter,
    /// or after a word it drops (partial, off limits or converted by gesture: only `Session` tells
    /// those apart), a word a list kept off limits on a line of its own, with the list's role. So
    /// does a correction the Decider chose and a password field stopped: at a boundary the session
    /// asks the focus only before it types one (I6). Not while paused, nor while a correction holds
    /// the key: it is decided on replay.
    private func deliverKey(_ raw: RawKey, _ meaning: KeyMeaning) -> Verdict {
        guard meaning == .boundary, !paused, inFlight == nil else { return deliver(.key(raw, meaning)) }
        let hadLetters = !session.isAtWordStart
        let asked = engine.decisions
        let passwordAnswers = metrics.passwordFieldWords
        let verdict = deliver(.key(raw, meaning))
        let line = Self.boundaryLine(
            hadLetters: hadLetters,
            decided: engine.decisions != asked,
            passwordStopped: metrics.passwordFieldWords != passwordAnswers,
            focus: lastFocus
        )
        if let line { log.notice("\(line, privacy: .public)") }
        return verdict
    }

    /// The line a boundary leaves in the log; nil for a decided word nothing stopped. `focus`: the
    /// session's last focus answer, given at that word's start. Fixed phrases, a flag and an AX role:
    /// no text (I1).
    static func boundaryLine(
        hadLetters: Bool,
        decided: Bool,
        passwordStopped: Bool,
        focus: (offLimits: Bool, kind: FocusedField.Kind?)
    ) -> String? {
        guard !decided else { return passwordStopped ? "correction not typed: the focus is a password field" : nil }
        if hadLetters, focus.offLimits, case .list(let role)? = focus.kind {
            return "word not corrected: the focus is a list role=\(role)"
        }
        return "boundary undecided hadLetters=\(hadLetters)"
    }

    /// A key typed in a layout the session lacks — an input method, or one enabled before the
    /// rebuild caught up (D2). Which keys type text there is not known, so any key that is no
    /// boundary, word end (Return, Enter), Backspace, caret move or shortcut counts as a letter of
    /// it: the session forgets the word.
    private static func meaning(_ keyCode: UInt16, _ flags: CGEventFlags, inUnknown layout: LayoutID) -> KeyMeaning {
        let meaning = KeyClassifier.meaning(keyCode: keyCode, flags: flags, layout: UnknownLayout(id: layout))
        guard meaning == .other else { return meaning }
        return .letter(KeyClassifier.keystroke(keyCode, flags), layout: layout)
    }

    /// I6: the session's focus question, answered and counted by `offLimitsFocus`, the answer kept
    /// in `lastFocus`. No log line of its own: when the owner types a password is not the log's to
    /// keep; a list shows at its word's boundary.
    private func focusIsOffLimits() -> Bool {
        lastFocus = offLimitsFocus.answer(skippingLists: skipsListsAndTables, counting: &metrics)
        return lastFocus.offLimits
    }

    /// The session's caret question, asked at the first letter of a word Backspace made partial
    /// (never by the tap on a Backspace: the app has erased nothing yet then).
    private func caretIsAtFieldStart() -> Bool {
        Self.caretAnswer(focusedField.caretAtStart(), counting: &metrics)
    }

    /// What the caret as `FocusedField` read it (`atStart`) answers the session: a yes is counted in
    /// `caretAtFieldStart`; nil, a selected range AX could not read, in `caretUnreadable`, answering no.
    static func caretAnswer(_ atStart: Bool?, counting metrics: inout TapMetrics) -> Bool {
        guard let atStart else {
            metrics.caretUnreadable += 1
            return false
        }
        if atStart { metrics.caretAtFieldStart += 1 }
        return atStart
    }

    private func flagsChanged(_ event: CGEvent) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        guard let keyCode = UInt16(exactly: code) else {
            log.error("flagsChanged with key code \(code) out of range passed through")
            gesture.otherInput()
            return
        }
        guard gesture.flagsChanged(keyCode: keyCode, flags: event.flags, at: ContinuousClock.now) else { return }
        metrics.gestures += 1
        deliver(.gesture)
    }

    /// The system disabled the tap (Страховка): while the process holds the Accessibility grant,
    /// enable it again, let the held keys go as they are (I5), forget the word. Without the grant
    /// the controller stops and tells `grantLost`, both once this callback has returned: the tap's
    /// port is never invalidated inside its own callback. Not when the app stopped it meanwhile.
    private func restart(after type: CGEventType) {
        guard let tap else { return }
        guard AXIsProcessTrusted() else {
            log.error("tap disabled by the system (event type \(type.rawValue)) without the Accessibility grant; stopping")
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard !self.stopped else { return }
                    self.stop()
                    self.grantLost?()
                }
            }
            return
        }
        CGEvent.tapEnable(tap: tap, enable: true)
        metrics.tapRestarts += 1
        releaseInFlight()
        deliver(.reset(.tapRestarted))
        log.error("tap disabled by the system (event type \(type.rawValue)); enabled again tapRestarts=\(self.metrics.tapRestarts)")
    }

    // MARK: The system's notifications

    private func watchTheSystem() {
        appSwitchObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { _ = self?.deliver(.reset(.appSwitched)) }
        }
        observers.append(DistributedObserver(name: kTISNotifySelectedKeyboardInputSourceChanged) { [weak self] in
            self?.selectedLayoutChanged()
        })
        observers.append(DistributedObserver(name: kTISNotifyEnabledKeyboardInputSourcesChanged) { [weak self] in
            self?.enabledLayoutsChanged()
        })
        let poll = Timer(timeInterval: Self.secureInputPollInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.pollSecureInput() }
        }
        RunLoop.main.add(poll, forMode: .common)
        secureInputPoll = poll
    }

    private func selectedLayoutChanged() {
        let own = ownSwitch
        ownSwitch = nil
        if let own, own == InputSources.currentID() { return }
        metrics.manualLayoutSwitches += 1
        deliver(.reset(.manualLayoutSwitch))
    }

    /// D2: the tables come from the enabled layouts, so they are read again; the correction in
    /// flight goes first, as the new session knows nothing of it (I5). Layouts that cannot be read
    /// leave the engine and the session as they are.
    private func enabledLayoutsChanged() {
        releaseInFlight()
        let layouts: [SystemLayoutTable]
        do {
            layouts = try SystemLayouts.enabled()
        } catch {
            metrics.layoutReadFailures += 1
            log.error("""
                the enabled layouts were not read; the engine stays: \(String(describing: error), privacy: .public) \
                layoutReadFailures=\(self.metrics.layoutReadFailures)
                """)
            return
        }
        let started = ContinuousClock.now
        engine = engine.rebuilt(for: layouts)
        session = makeSession()
        generation += 1
        deliver(.paused(paused))
        metrics.layoutRebuilds += 1
        let elapsed = (ContinuousClock.now - started) / .milliseconds(1)
        log.notice("""
            layouts rebuilt count=\(layouts.count) languages=\(self.languageCodes, privacy: .public) \
            ms=\(elapsed, format: .fixed(precision: Self.timingFractionDigits)) layoutRebuilds=\(self.metrics.layoutRebuilds)
            """)
    }

    private func pollSecureInput() {
        let on = IsSecureEventInputEnabled()
        guard on != secureInputOn else { return }
        secureInputOn = on
        log.notice("secureInput=\(on)")
        secureInputChanged?(on)
        guard on else { return }
        metrics.secureInputStarts += 1
        deliver(.reset(.secureInput))
    }

    // MARK: The session and its effects

    /// The first session and every rebuilt one, over the engine's layouts. Its focus and caret
    /// questions (I6) and its decide line hold this controller weakly: the controller owns the
    /// session, which asks only while the controller handles an event.
    private func makeSession() -> Session {
        Self.session(
            over: engine,
            log: log,
            focusIsOffLimits: { [weak self] in self?.focusIsOffLimits() ?? false },
            caretAtFieldStart: { [weak self] in self?.caretIsAtFieldStart() ?? false },
            focusRole: { [weak self] in self?.lastFocus.kind?.role }
        )
    }

    /// Every decision goes to the log with its path (P11): the word's key count and layout, never
    /// its keys (I1), and `focusRole`, the role AX read at the word's start (the focus question
    /// before typing comes after the decision).
    private static func session(
        over engine: WordEngine,
        log: Logger,
        focusIsOffLimits: @escaping () -> Bool,
        caretAtFieldStart: @escaping () -> Bool,
        focusRole: @escaping () -> String?
    ) -> Session {
        Session(layouts: engine.layouts, focusIsOffLimits: focusIsOffLimits, caretAtFieldStart: caretAtFieldStart, decide: { input in
            let (decision, reason) = engine.explain(input)
            log.notice("""
                decide letters=\(input.keys.count) layout=\(input.layout.rawValue, privacy: .public) \
                focusRole=\(focusRole() ?? "none", privacy: .public) \
                reason=\(reason.rawValue, privacy: .public) result=\(decision == .keep ? "keep" : "convert", privacy: .public)
                """)
            return decision
        })
    }

    /// Nothing reaches the session of a stopped controller, a deadline armed before `stop()` included.
    @discardableResult
    private func deliver(_ event: SessionEvent) -> Verdict {
        guard !stopped else { return .pass }
        let output = session.handle(event)
        switch event {
        case .sentinel(let id):
            settled(id, bySentinel: true, output)
        case .deadline(let id):
            settled(id, bySentinel: false, output)
        default:
            break
        }
        for effect in output.effects { perform(effect) }
        return output.verdict
    }

    private func perform(_ effect: Effect) {
        switch effect {
        case .inject(let injection):
            inject(injection)
        case .selectLayout(let layout):
            select(layout)
        case .replay(let keys):
            metrics.replayedKeys += keys.count
            post(factory.events(replaying: keys))
        case .learn(let word):
            learn(word)
        case .countConversion(let typed, let converted):
            count(typed: typed, converted: converted)
        case .forgetConversion(let typed):
            forgetConversion(typed: typed)
        case .convertSelection:
            metrics.selectionConversions += 1
            // Outside the tap callback: the main actor runs it once the callback has returned.
            Task { @MainActor [weak self] in await self?.convertSelection() }
        case .indicate:
            let started = ContinuousClock.now
            onIndicate()
            inFlight?.indicated = started..<ContinuousClock.now
        }
    }

    private func inject(_ injection: Injection) {
        let events = factory.events(for: injection)
        let missing = EventFactory.eventCount(for: injection) - events.count
        if missing != 0 {
            metrics.eventCreationFailures += 1
            log.error("\(missing) events of a correction could not be created")
        }
        inFlight = (injection.id, ContinuousClock.now, nil)
        metrics.corrections += 1
        post(events)
        let id = injection.id
        let armedIn = generation
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.correctionDeadline) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.generation == armedIn else { return }
                self.deliver(.deadline(id))
            }
        }
    }

    /// D6 step 4: on success the layout follows the text, as our own switch, and the icon flashes;
    /// not once the controller stopped.
    private func convertSelection() async {
        guard let conversion = await selection.convert(layouts: layoutsForSelection()), !stopped else { return }
        select(conversion.target)
        onIndicate()
    }

    /// The layouts read anew: a selection is looked up character by character, and which key types «ё»
    /// depends on the keyboard typed on last (pitfalls K37). Unreadable: the engine's.
    private func layoutsForSelection() -> [any LayoutTable] {
        do {
            return try SystemLayouts.enabled()
        } catch {
            metrics.layoutReadFailures += 1
            log.error("the layouts were not read for a selection; the engine's are used: \(String(describing: error), privacy: .public)")
            return engine.layouts
        }
    }

    /// The safety net: the correction in flight settles as at its deadline, so the keys it holds
    /// leave now (I5).
    private func releaseInFlight() {
        guard let inFlight else { return }
        deliver(.deadline(inFlight.id))
    }

    private func settled(_ id: CorrectionID, bySentinel: Bool, _ output: SessionOutput) {
        guard let inFlight, inFlight.id == id else {
            if bySentinel { metrics.staleSentinels += 1 }
            return
        }
        self.inFlight = nil
        let now = ContinuousClock.now
        let elapsed = (now - inFlight.posted) / .milliseconds(1)
        let held = output.effects.reduce(0) { count, effect in
            if case .replay(let keys) = effect { count + keys.count } else { count }
        }
        if bySentinel {
            metrics.settledBySentinel += 1
            metrics.longestCorrectionMs = max(metrics.longestCorrectionMs, elapsed)
        } else {
            metrics.settledByDeadline += 1
        }
        let level: OSLogType = bySentinel ? .default : .error
        let settledBy = bySentinel ? "sentinel" : "deadline"
        guard let indicated = inFlight.indicated else {
            log.log(level: level, """
                correction settledBy=\(settledBy, privacy: .public) \
                ms=\(elapsed, format: .fixed(precision: Self.timingFractionDigits)) held=\(held) \
                corrections=\(self.metrics.corrections) settledByDeadline=\(self.metrics.settledByDeadline)
                """)
            return
        }
        // P11: where the time goes — posting and the layout switch, the flash (and sound), then the
        // wait for the sentinel (or the deadline).
        let toIndicate = (indicated.lowerBound - inFlight.posted) / .milliseconds(1)
        let indicating = (indicated.upperBound - indicated.lowerBound) / .milliseconds(1)
        let afterIndicate = (now - indicated.upperBound) / .milliseconds(1)
        log.log(level: level, """
            correction settledBy=\(settledBy, privacy: .public) \
            ms=\(elapsed, format: .fixed(precision: Self.timingFractionDigits)) \
            toIndicateMs=\(toIndicate, format: .fixed(precision: Self.timingFractionDigits)) \
            indicateMs=\(indicating, format: .fixed(precision: Self.timingFractionDigits)) \
            afterIndicateMs=\(afterIndicate, format: .fixed(precision: Self.timingFractionDigits)) held=\(held) \
            corrections=\(self.metrics.corrections) settledByDeadline=\(self.metrics.settledByDeadline)
            """)
    }

    private func select(_ layout: LayoutID) {
        guard InputSources.currentID() != layout else { return }
        do {
            try InputSources.select(layout)
            ownSwitch = layout
            metrics.ownLayoutSwitches += 1
        } catch {
            metrics.layoutSwitchFailures += 1
            log.error("layout switch failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// D4, D6: the word joins the owner's glossary at once; his file keeps it for the next launch.
    private func learn(_ word: String) {
        engine.learn(word)
        metrics.learnedWords += 1
        do {
            try glossaryFile.append(word)
        } catch {
            metrics.learnFailures += 1
            log.error("the glossary file did not take the word: \(String(describing: error), privacy: .public)")
        }
    }

    /// D4 (P15): a manual conversion left standing counts once more in the owner's file, and the
    /// engine takes the pairs the file now holds; on an error the engine keeps its pairs. The log
    /// line carries the count and whether the pair is a rule, never its words (I1).
    private func count(typed: String, converted: String) {
        do {
            let learned = try glossaryFile.count(typed: typed, converted: converted)
            engine.replaceLearned(with: learned)
            log.notice("conversion counted count=\(learned.count(of: typed)) rule=\(learned.rule(for: typed) != nil)")
        } catch {
            log.error("the glossary file did not take the conversion: \(String(describing: error), privacy: .public)")
        }
    }

    /// D4 (P15): the owner undid a learned rule's correction: its pair counts 0 again in his file and
    /// in the engine.
    private func forgetConversion(typed: String) {
        do {
            engine.replaceLearned(with: try glossaryFile.forget(typed: typed))
            log.notice("conversion rule forgotten")
        } catch {
            log.error("the glossary file did not forget the conversion: \(String(describing: error), privacy: .public)")
        }
    }

    private func post(_ events: [CGEvent]) {
        for event in events { event.post(tap: .cghidEventTap) }
    }

    private var languageCodes: String {
        engine.languages.map(\.code).joined(separator: ",")
    }
}

/// A layout without tables: KeyChang cannot tell what it types.
private struct UnknownLayout: LayoutTable {
    let id: LayoutID
    /// Never asked: the session and the Decider only see layouts they were given.
    let language = Language("")

    func render(_ stroke: Keystroke) -> String? {
        nil
    }

    func keystroke(typing character: Character) -> Keystroke? {
        nil
    }
}
