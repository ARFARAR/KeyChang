/// The session model: it follows the word before the caret
/// from the tap's events, asks the Decider at a word boundary (D3), answers the gesture (D6) and
/// the pause (D7), and holds the user's keys while a correction is in flight (I5). It keeps each
/// key's keystroke and the text its event typed (D12), in memory only: the only text it hands out is
/// in `WordInput.typed`, `Effect.learn`, `.countConversion`, `.forgetConversion` and `TypedKey` (I1).
/// Where the focus is off limits it keeps, rewinds and types nothing (I6).
public struct Session {
    private let layouts: [any LayoutTable]
    /// I6: whether the keyboard focus is off limits: a password field, or a list the owner keeps off
    /// limits. Asked at most once per event: before a word's first letter or accent, before a
    /// Backspace that brings a word back and before typing anything.
    private let focusIsOffLimits: () -> Bool
    /// Whether the caret is at the start of the focused field. KeyChangMac's answer must come from the
    /// focused element's selected text range (location 0), never its text; the default is no. Asked
    /// at most once per event: at the first letter of a partial word, once the focus said it is not
    /// off limits.
    private let caretAtFieldStart: () -> Bool
    private let decide: (WordInput) -> Decision
    /// The word in progress: the last of the text before the caret.
    private var current = Word()
    /// The text before the caret the session saw typed since the last reset, up to `current`,
    /// oldest first: each word with the key typed after it, the most recent `phraseWordLimit`
    /// (I7.2). The context (D3) derives from it, the finished word a gesture reaches (D6 step 3) from its
    /// entries from `rewindStart` on; Backspace rewinds it.
    private var seen: [FinishedWord] = []
    /// The first entry of `seen` Backspace can bring back and a gesture can reach: those before it
    /// end in or precede a Tab (R2), still on screen for the context.
    private var rewindStart = 0
    private var undo: Undo?
    /// D4: what an automatic correction the last gesture took back teaches once it is left so; the next
    /// gesture, with no key between, brings the correction back and nothing is taught.
    private var takenBack: Effect?
    /// D4: what the event being handled teaches by leaving the last gesture's outcome standing.
    private var leftStanding: Effect?
    private var paused = false
    private var phase = Phase.idle
    private var nextID = Session.firstCorrectionID

    /// Corrections are numbered from one, in the order their Injections are made.
    private static let firstCorrectionID = CorrectionID(1)
    /// A Space is one character on screen, erased by one Backspace; a Tab is never erased (`isTab`).
    private static let boundaryLength = 1
    /// Bounds the words kept in memory (I7.2), so how far back Backspace rewinds.
    private static let phraseWordLimit = 30
    private static let passed = SessionOutput(verdict: .pass, effects: [])
    private static let swallowed = SessionOutput(verdict: .swallow, effects: [])

    public init(
        layouts: [any LayoutTable],
        focusIsOffLimits: @escaping () -> Bool,
        caretAtFieldStart: @escaping () -> Bool = { false },
        decide: @escaping (WordInput) -> Decision
    ) {
        self.layouts = layouts
        self.focusIsOffLimits = focusIsOffLimits
        self.caretAtFieldStart = caretAtFieldStart
        self.decide = decide
    }

    /// True until the word before the caret has its first letter or accent.
    public var isAtWordStart: Bool { current.layout == nil }

    /// The answer to `event`, with what the gesture's outcome it left standing teaches, once (D4, P15).
    public mutating func handle(_ event: SessionEvent) -> SessionOutput {
        let output = respond(to: event)
        guard let taught = leftStanding else { return output }
        leftStanding = nil
        return SessionOutput(verdict: output.verdict, effects: output.effects + [taught])
    }

    private mutating func respond(to event: SessionEvent) -> SessionOutput {
        switch event {
        case .key(let raw, let meaning):
            return key(raw, meaning)
        case .reset:
            forget()
            return Self.passed
        case .sentinel(let id):
            return settle(id, bySentinel: true)
        case .deadline(let id):
            return settle(id, bySentinel: false)
        case .gesture:
            return paused ? Self.passed : gesture()
        case .paused(let paused):
            self.paused = paused
            forget()
            return Self.passed
        }
    }

    // MARK: Keys

    private mutating func key(_ raw: RawKey, _ meaning: KeyMeaning) -> SessionOutput {
        // Any key ends the moment a gesture can still undo the last correction (D6 step 1).
        dropUndo()
        // Held even when paused: they must leave after the keys held before them (I5).
        if case .injecting(let id, var held) = phase {
            held.append(raw)
            phase = .injecting(id, held: held)
            return Self.swallowed
        }
        guard !paused else { return Self.passed }
        switch meaning {
        case .letter(let stroke, let layout, let text):
            letter(stroke, typing: text, in: layout)
        case .accent(let layout):
            accent(in: layout)
        case .backspace:
            backspace()
        case .boundary:
            return boundary(raw)
        case .wordEnd, .caretMove, .shortcut:
            forget()
        case .caretStep:
            // Owner's decision of 2026-11-17: what follows is most likely an edit inside a word, so the
            // next word is partial, as past what Backspace can bring back; the field's start lifts it.
            forget()
            current.partial = true
        case .other:
            break
        }
        return Self.passed
    }

    private mutating func letter(_ stroke: Keystroke, typing text: String?, in layout: LayoutID) {
        guard layouts.contains(where: { $0.id == layout }) else {
            // Enabled after this session was built, before KeyChangMac rebuilt it (D2): a race with
            // the outside world, not a broken contract. Nothing before the caret is known any more.
            forget()
            return
        }
        // A word typed off limits (I6): its letters and length are never kept, so nothing before
        // it is. The answer before its first letter decides, whatever an earlier one said.
        if isAtWordStart {
            current.secure = offLimitsFocused()
            // Partial here only after a Backspace past what the session saw (a yes above forgot the
            // mark): with the caret at the field's start no text is before the word, as after a reset.
            if current.partial, caretAtFieldStart() { current.partial = false }
        }
        if let start = current.layout, start != layout, !current.secure {
            // A letter of another layout starts a fresh word, glued on screen to the one before it:
            // where the word it belongs to starts is not at hand.
            finish(current, boundary: nil)
            current = Word(partial: true)
        }
        if current.layout == nil {
            current.layout = layout
            current.typedIn = layout
        }
        // How much of an accented word is on screen is not known: its letters are not kept (D12).
        guard !current.secure, !current.accented else { return }
        current.keys.append(WordKey(stroke: stroke, typedIn: layout, text: text))
        current.decided = false
    }

    /// D12: what an accent leaves on screen is not known, and in a terminal ⌥ with a letter may move
    /// the caret, so nothing before it is at hand any more, and its word is left alone to its boundary.
    private mutating func accent(in layout: LayoutID) {
        guard layouts.contains(where: { $0.id == layout }) else {
            // As for a letter of a layout enabled after this session was built.
            forget()
            return
        }
        if isAtWordStart {
            // As before a first letter (I6), whatever an earlier answer said.
            guard !offLimitsFocused() else {
                current = Word(layout: layout, typedIn: layout, secure: true)
                return
            }
        } else if current.secure || current.accented {
            return
        }
        forget()
        current = Word(layout: layout, typedIn: layout, accented: true)
    }

    /// Rewinds the text before the caret: the word in progress, the word at hand and the context are as
    /// they were before the erased character was typed, the words shown as they are now. Past what
    /// the session saw, the next word joins text it never saw; where the focus is off limits
    /// nothing comes back (I6).
    private mutating func backspace() {
        // Inside a word typed off limits nothing is kept (I6), so nothing is erased; how much of an
        // accented word is left is not known, so it stays accented (D12).
        guard !current.secure, !current.accented else { return }
        guard current.layout == nil else {
            current.keys.removeLast()
            // An edited word is decided whole at its boundary, as it now stands.
            current.decided = false
            guard current.keys.isEmpty else { return }
            if let glued = seen.last, glued.boundary == nil {
                // The word of another layout it was glued to is the one before the caret again.
                current = seen.removeLast().word
            } else {
                current = Word(partial: current.partial)
            }
            return
        }
        guard seen.count > rewindStart else {
            // Before the last reset, a Tab, a word typed off limits or `phraseWordLimit` words back:
            // the next word joins text the session never saw, unless its first letter finds the caret
            // at the field's start. Not asked here: when the tap sees it, the app has erased nothing yet.
            forget()
            current.partial = true
            return
        }
        if offLimitsFocused() {
            // The focus moved unseen to where it is off limits: what is typed there is never kept.
            current.secure = true
            return
        }
        // The boundary after the last word is erased: that word is the one before the caret again.
        current = seen.removeLast().word
    }

    /// Space or Tab (D3): a whole word in its own layout goes to the Decider, unless it is accented
    /// (D12) or Backspace brought it back as it was decided. No correction is typed where the focus is
    /// off limits (I6).
    private mutating func boundary(_ raw: RawKey) -> SessionOutput {
        var word = current
        current = Word()
        // A word typed off limits (I6): nothing of it or before it is kept. A Tab after it is, alone:
        // right after a Tab the gesture does nothing (R2).
        guard !word.secure else {
            if isTab(raw) { finish(Word(), boundary: raw) }
            return Self.passed
        }
        guard let layout = word.layout else {
            // No word: the boundary alone, kept so that Backspace knows what it erases.
            finish(word, boundary: raw)
            return Self.passed
        }
        let decision = word.partial || word.accented || word.converted || word.decided
            ? Decision.keep
            : decide(WordInput(
                keys: word.keys.map(\.stroke),
                layout: layout,
                context: DecisionContext(previousWordLanguage: phraseLanguage),
                typed: word.keys.contains { $0.text != nil } ? shownTexts(of: word.keys, in: layout) : nil
            ))
        word.decided = true
        guard case .convert(let conversion) = decision else {
            finish(word, boundary: raw)
            return Self.passed
        }
        precondition(conversion.target != layout, "the Decider converted a word into its own layout")
        // Nothing is typed where the focus is off limits: the boundary goes through as typed, a Tab
        // kept alone as after a word typed off limits.
        guard !offLimitsFocused() else {
            if isTab(raw) { finish(Word(), boundary: raw) }
            return Self.passed
        }
        precondition(conversion.characters.count == word.keys.count, "the Decider converted a word without one text per keystroke")
        // The boundary was swallowed: it is not on screen yet. Keys that go back to the layout they
        // were typed in type their own texts, as the word shows them from then on (D12).
        let injection = inject(
            word.keys,
            shownIn: layout,
            as: zip(word.keys, conversion.characters).map { $0.ownText(in: conversion.target) ?? $1 },
            boundary: raw,
            boundaryOnScreen: false
        )
        word.layout = conversion.target
        finish(word, boundary: raw)
        // After a Tab the word is out of the gesture's reach: there is nothing to undo.
        if !isTab(raw) { undo = Undo(original: layout, kind: .automatic(learned: conversion.learned)) }
        var effects = [injection]
        if conversion.switchesLayout { effects.append(.selectLayout(conversion.target)) }
        effects.append(.indicate)
        return SessionOutput(verdict: .swallow, effects: effects)
    }

    // MARK: Gesture (D6)

    private mutating func gesture() -> SessionOutput {
        guard case .idle = phase, !current.secure, !accentedAtHand else { return Self.passed }
        guard let word = wordAtHand else {
            precondition(undo == nil, "an undoable correction left no word at hand")
            // Right after a Tab, which may have moved the focus or selected the next field's text
            // (R2): nothing is converted, not even the selection.
            guard seen.isEmpty || seen.count > rewindStart else { return Self.passed }
            // The selection is retyped where the session cannot see (P9): nothing before the caret
            // is known any more.
            forget()
            return SessionOutput(verdict: .pass, effects: [.convertSelection])
        }
        // The boundary after the word at hand is on screen: it is erased and typed again too.
        let boundaryOnScreen = word.boundary != nil
        if let undo {
            // Every undo types: never where the focus is off limits (I6).
            guard !offLimitsFocused() else { return Self.passed }
            // Step 1: the word goes back to the keys' own texts and layout.
            let texts = shownTexts(of: word.keys, in: undo.original)
            let injection = inject(
                word.keys,
                shownIn: word.layout,
                as: texts,
                boundary: word.boundary,
                boundaryOnScreen: boundaryOnScreen
            )
            show(in: undo.original)
            // Taken back, a manual conversion counts nothing; when it had brought an automatic correction
            // back, that one is taken back again. D4: the glossary holds the core, which the Decider looks
            // the word up by; a word with no letter has none. A correction by a learned rule forgets its
            // pair instead (P15).
            let core = wordCore(of: texts.joined())
            takenBack = switch undo.kind {
            case .manual(let correction): correction
            case .automatic(let learned): core.isEmpty ? nil : learned ? .forgetConversion(typed: core) : .learn(core)
            }
            self.undo = nil
            return SessionOutput(verdict: .pass, effects: [injection, .selectLayout(undo.original)])
        }
        // Steps 2 and 3: the word at hand in the next layout.
        let target = layout(after: word.layout)
        guard let texts = texts(of: word.keys, in: target) else { return Self.passed }
        guard !offLimitsFocused() else { return Self.passed }
        let injection = inject(
            word.keys,
            shownIn: word.layout,
            as: texts,
            boundary: word.boundary,
            boundaryOnScreen: boundaryOnScreen
        )
        show(in: target)
        // D4 (P15): the pair is what the owner typed and what he made of it, the word's core in the
        // layout its keys were typed in. Back into that layout the word is his again: nothing counts.
        guard let typedIn = word.typedIn else { preconditionFailure("a word on screen with no layout it was typed in") }
        let typed = target == typedIn ? nil : self.texts(of: word.keys, in: typedIn)
        // An automatic correction brought back is the Decider's: no pair of the owner's counts.
        let pair = takenBack == nil ? typed.flatMap { ConversionPair(typed: $0, converted: texts) } : nil
        undo = Undo(original: word.layout, kind: .manual(bringsBack: takenBack), pair: pair)
        takenBack = nil
        return SessionOutput(verdict: .pass, effects: [injection, .selectLayout(target), .indicate])
    }

    /// D12: the word at hand, in progress or the last one finished, is accented: how many characters
    /// it shows is not known, so the gesture does nothing.
    private var accentedAtHand: Bool {
        current.layout == nil ? seen.last?.word.accented == true : current.accented
    }

    /// The word a gesture acts on (D6 steps 1–3): the word in progress, else the last finished one with its
    /// boundary; nil after a partial start, two boundaries in a row, an accented word (D12), a Tab
    /// (`rewindStart`) or at the start of what the session saw.
    private var wordAtHand: ShownWord? {
        if let layout = current.layout { return (current.keys, layout, nil, current.typedIn) }
        guard !current.partial, let entry = seen[rewindStart...].last, !entry.word.accented,
              let layout = entry.word.layout, let boundary = entry.boundary else { return nil }
        return (entry.word.keys, layout, boundary, entry.word.typedIn)
    }

    /// `wordAtHand` now shows the characters of `layout`, as the owner chose by gesture: it is not
    /// corrected automatically any more.
    private mutating func show(in layout: LayoutID) {
        if current.layout != nil {
            current.layout = layout
            current.converted = true
        } else {
            seen[seen.endIndex - 1].word.layout = layout
            seen[seen.endIndex - 1].word.converted = true
        }
    }

    // MARK: Corrections in flight (I5)

    /// Starts a correction: erases `keys` as they show in `shown` (and the boundary after them when
    /// it is on screen), types `texts` key by key (pitfalls K11), then re-posts `boundary`.
    private mutating func inject(
        _ keys: [WordKey],
        shownIn shown: LayoutID,
        as texts: [String],
        boundary: RawKey?,
        boundaryOnScreen: Bool
    ) -> Effect {
        precondition(texts.count == keys.count, "a correction needs one text per keystroke")
        let erased = shownTexts(of: keys, in: shown).joined().count + (boundaryOnScreen ? Self.boundaryLength : 0)
        return start(
            backspaces: erased,
            keys: zip(keys, texts).map { TypedKey(stroke: $0.stroke, text: $1) },
            boundary: boundary
        )
    }

    /// Puts a correction in flight under the next ID: the user's keys are held until it settles.
    private mutating func start(backspaces: Int, keys: [TypedKey], boundary: RawKey?) -> Effect {
        guard case .idle = phase else { preconditionFailure("a correction started while another one is in flight") }
        let id = nextID
        nextID = CorrectionID(id.rawValue + 1)
        phase = .injecting(id, held: [])
        return .inject(Injection(id: id, backspaces: backspaces, keys: keys, boundary: boundary))
    }

    /// Our own sentinel never reaches an app; a deadline is a timer with nothing to swallow.
    private mutating func settle(_ id: CorrectionID, bySentinel: Bool) -> SessionOutput {
        let verdict: Verdict = bySentinel ? .swallow : .pass
        guard case .injecting(let inFlight, let held) = phase, inFlight == id else {
            return SessionOutput(verdict: verdict, effects: [])
        }
        phase = .idle
        // The safety net: without its sentinel the screen may no longer match the buffer.
        if !bySentinel { forget() }
        return SessionOutput(verdict: verdict, effects: held.isEmpty ? [] : [.replay(held)])
    }

    // MARK: Helpers

    /// Forgets the text before the caret: the word in progress, the word at hand and
    /// what Backspace can bring back; a correction in flight stays.
    private mutating func forget() {
        current = Word()
        seen.removeAll()
        rewindStart = seen.startIndex
        dropUndo()
    }

    /// Ends what a gesture could still turn, by anything but a gesture: what stands is taught in this
    /// event's output (D4, P15), a manual conversion's pair or an automatic correction taken back.
    private mutating func dropUndo() {
        if let pair = undo?.pair { leftStanding = .countConversion(typed: pair.typed, converted: pair.converted) }
        if let takenBack { leftStanding = takenBack }
        undo = nil
        takenBack = nil
    }

    /// I6: asks `focusIsOffLimits`; true off limits (a password field, or a list the owner keeps off
    /// limits), where nothing before the caret is kept: it is all forgotten first.
    private mutating func offLimitsFocused() -> Bool {
        guard focusIsOffLimits() else { return false }
        forget()
        return true
    }

    /// Puts `word` before the caret, followed by `boundary`, or glued on screen to the next word
    /// when nil. The oldest falls out past `phraseWordLimit` (I7.2); a Tab ends what Backspace can
    /// bring back and what a gesture reaches (R2).
    private mutating func finish(_ word: Word, boundary: RawKey?) {
        seen.append(FinishedWord(word: word, boundary: boundary))
        let excess = seen.count - Self.phraseWordLimit
        if excess > 0 {
            seen.removeFirst(excess)
            rewindStart = max(rewindStart - excess, seen.startIndex)
        }
        if let boundary, isTab(boundary) { rewindStart = seen.endIndex }
    }

    /// The D3 context: the language the last finished word before the caret shows; nil at the start
    /// of what the session saw or after a partial word, unless the owner converted it by gesture.
    private var phraseLanguage: Language? {
        guard let word = seen.last(where: { $0.word.layout != nil })?.word,
              let layout = word.layout, !word.partial || word.converted else { return nil }
        return table(layout).language
    }

    /// A Tab may move the focus or type an indent or a completion (R2). The layout tables leave its
    /// "\t" out as a control character, while Space renders in every layout; a boundary some layout
    /// renders nothing for counts as a Tab, so every boundary a gesture types again types in every layout.
    private func isTab(_ boundary: RawKey) -> Bool {
        // RawKey's flags are opaque to the core; Shift and Caps Lock change nothing for Space or Tab.
        let stroke = Keystroke(keyCode: boundary.keyCode, shift: false, capsLock: false)
        return layouts.contains { $0.render(stroke) == nil }
    }

    private func table(_ id: LayoutID) -> any LayoutTable {
        guard let table = layouts.first(where: { $0.id == id }) else {
            preconditionFailure("layout \(id) is not one of the session's layouts")
        }
        return table
    }

    /// The layout after `id` in the session's order, wrapping around.
    private func layout(after id: LayoutID) -> LayoutID {
        guard let index = layouts.firstIndex(where: { $0.id == id }) else {
            preconditionFailure("layout \(id) is not one of the session's layouts")
        }
        let next = layouts.index(after: index)
        return layouts[next == layouts.endIndex ? layouts.startIndex : next].id
    }

    /// The one rule for what a word shows in `layout` (D12): a key's own text in the layout it was
    /// typed in, the table's elsewhere or without one; nil when a key types nothing there.
    private func texts(of keys: [WordKey], in layout: LayoutID) -> [String]? {
        let table = table(layout)
        let texts = keys.compactMap { $0.ownText(in: layout) ?? table.render($0.stroke) }
        return texts.count == keys.count ? texts : nil
    }

    /// What each key types in the layout the word was typed or shown in, which renders all of them.
    private func shownTexts(of keys: [WordKey], in layout: LayoutID) -> [String] {
        guard let texts = texts(of: keys, in: layout) else {
            preconditionFailure("a key of the word types nothing in layout \(layout), where it was shown")
        }
        return texts
    }
}

/// One key of a word: its keystroke (D2) and what its event typed (D12).
private struct WordKey {
    let stroke: Keystroke
    /// The layout it was typed in, not always the word's: a word converted and brought back by
    /// Backspace goes on in the layout it shows.
    let typedIn: LayoutID
    /// Nil when the event gave no text of its own.
    let text: String?

    /// `text` where the key shows it: only in the layout it was typed in.
    func ownText(in layout: LayoutID) -> String? {
        layout == typedIn ? text : nil
    }
}

/// A word before the caret, as its keys, with what was decided about it.
private struct Word {
    var keys: [WordKey] = []
    /// The layout whose characters it shows: that of its first letter until a correction or a
    /// gesture; nil until it has one.
    var layout: LayoutID?
    /// D4 (P15): the layout of its first letter, what the owner typed it in; set with `layout` and
    /// never changed by a correction or a gesture. Backspace brings it back with
    /// the word; a word erased to nothing starts over.
    var typedIn: LayoutID?
    /// It joins text the session never saw (Backspace went past what it remembers) or a word of
    /// another layout glued before it: never corrected automatically.
    var partial = false
    /// The focus was off limits (I6) when asked before its first letter or accent, or before a
    /// Backspace at its start (its first letter then asks again). Nothing buffered, never decided.
    var secure = false
    /// An accent is in it (D12): it keeps its layout alone, for the context; nothing is buffered from
    /// then on, it is never decided or converted. Not `partial`:
    /// `caretAtFieldStart` lifts that.
    var accented = false
    /// The owner converted it by gesture (D6): its boundary does not ask the Decider.
    var converted = false
    /// Its boundary settled it and no letter changed since: when Backspace brings it back, its
    /// boundary does not ask the Decider again.
    var decided = false
}

/// A word before the caret with the key typed after it; no letters for a boundary with no word
/// kept before it (none typed, or one typed off limits).
private struct FinishedWord {
    var word: Word
    /// Nil when a letter of another layout followed it: the next word is glued to it on screen.
    let boundary: RawKey?
}

/// A word on screen as a gesture sees it: nil boundary for the word still being typed.
private typealias ShownWord = (keys: [WordKey], layout: LayoutID, boundary: RawKey?, typedIn: LayoutID?)

/// The correction a gesture can still undo (D6 step 1): until the next key or reset.
private struct Undo {
    /// The layout the word at hand showed before the correction.
    let original: LayoutID
    let kind: Kind
    /// D4 (P15): what a manual conversion of the word at hand counts when it is left standing; nil
    /// for an automatic correction.
    var pair: ConversionPair?

    enum Kind {
        /// An automatic correction: taken back and left so, it sends the word to the glossary (D4), or,
        /// made by a learned rule, forgets the rule's pair (P15).
        case automatic(learned: Bool)
        /// A manual conversion of the word at hand (D6 steps 2–3): the next gesture turns it back.
        /// `bringsBack`: what the automatic correction it brought back teaches when taken back again.
        case manual(bringsBack: Effect?)
    }
}

/// D4 (P15): a manual conversion's pair, the word's core as typed and as converted, case kept.
private struct ConversionPair {
    let typed: String
    let converted: String

    /// Nil when either core is empty, or would not read back from one line of the owner's file.
    init?(typed: [String], converted: [String]) {
        self.typed = wordCore(of: typed.joined())
        self.converted = wordCore(of: converted.joined())
        guard LearnedConversions.isWritable(self.typed), LearnedConversions.isWritable(self.converted) else { return nil }
    }
}

private enum Phase {
    case idle
    case injecting(CorrectionID, held: [RawKey])
}
