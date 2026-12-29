/// A key press as the tap delivers it: enough to replay it unchanged (invariant I5).
public struct RawKey: Hashable, Sendable {
    public let keyCode: UInt16
    /// The event's modifier flags, opaque to the core.
    public let flags: UInt64
    /// Another program's text on a key that does not type it (D12), so a replay types it whole; nil
    /// for the owner's keys, which the system types anew.
    public let text: String?

    public init(keyCode: UInt16, flags: UInt64, text: String? = nil) {
        self.keyCode = keyCode
        self.flags = flags
        self.text = text
    }
}

/// What a key press means for the word buffer. KeyChangMac classifies the press; the session
/// decides what to do with it.
public enum KeyMeaning: Equatable, Sendable {
    /// A printable key without ⌘, ⌃ or ⌥, typed in `layout`. `text`: what the event itself typed
    /// (D12); nil as `layout`'s table renders the key.
    case letter(Keystroke, layout: LayoutID, text: String? = nil)
    /// D12: ⌥ with a dead key or a letter («é», «ç»), a letter held down (the accent menu), or a text
    /// its key does not type (another program's): the word can not be retyped by its keys.
    case accent(layout: LayoutID)
    case backspace
    /// Space or Tab: ends the word and may correct it (D3).
    case boundary
    /// Return or Enter: ends the word and never corrects it, it is most likely a password (D3, R7).
    case wordEnd
    /// Up, Down, Home, End, page keys, Escape: the caret left the word.
    case caretMove
    /// Left or Right arrow, forward delete: the caret is next to text the session never saw.
    case caretStep
    /// Any key with ⌘ or ⌃, or with ⌥ when it is no `accent`.
    case shortcut
    /// Anything else (function keys and the like): leaves the buffer as it is.
    case other
}

/// Events after which the buffer no longer matches the text before the caret.
public enum ResetReason: Equatable, Sendable {
    case mouseDown
    case appSwitched
    case manualLayoutSwitch
    case secureInput
    /// The system disabled the tap (timeout or user input): keys may have passed unseen.
    case tapRestarted
}

/// Names one correction, so a late sentinel or deadline can never settle a newer one.
public struct CorrectionID: Hashable, Sendable {
    public let rawValue: UInt32

    public init(_ rawValue: UInt32) {
        self.rawValue = rawValue
    }
}

/// Everything the session reacts to (architecture "Модель сеанса").
public enum SessionEvent: Equatable, Sendable {
    case key(RawKey, KeyMeaning)
    case reset(ResetReason)
    /// Our own sentinel came back through the tap: the correction reached the event stream.
    case sentinel(CorrectionID)
    /// The correction's deadline passed without its sentinel (the safety net).
    case deadline(CorrectionID)
    /// Double right ⌥ (D6).
    case gesture
    /// D7 «Выключить» (true) / «Включить» (false).
    case paused(Bool)
}

/// What happens to the event that was just handled.
public enum Verdict: Equatable, Sendable {
    case pass
    case swallow
}

/// One key typed back during a correction: its own keystroke, carrying the text it must type.
public struct TypedKey: Equatable, Sendable {
    public let stroke: Keystroke
    public let text: String

    public init(stroke: Keystroke, text: String) {
        self.stroke = stroke
        self.text = text
    }
}

/// Events to post for one correction, in this order: backspaces, keys, the boundary key, then
/// the sentinel carrying `id`.
public struct Injection: Equatable, Sendable {
    public let id: CorrectionID
    public let backspaces: Int
    public let keys: [TypedKey]
    /// The boundary key posted again after the word: the swallowed one of an automatic
    /// correction, or the one after the last word for an undo or a last-word conversion; nil when
    /// the gesture converts the word still being typed.
    public let boundary: RawKey?

    public init(id: CorrectionID, backspaces: Int, keys: [TypedKey], boundary: RawKey?) {
        self.id = id
        self.backspaces = backspaces
        self.keys = keys
        self.boundary = boundary
    }
}

/// Work the session asks KeyChangMac to do, in order.
public enum Effect: Equatable, Sendable {
    case inject(Injection)
    case selectLayout(LayoutID)
    /// Held user keys, posted again as fresh events (I5).
    case replay([RawKey])
    /// An automatic correction undone by gesture and left so: the original word's core (`wordCore`), as
    /// typed, joins the user glossary (D4, D6).
    case learn(String)
    /// D4 (P15): a manual conversion of the word at hand left standing: its core as shown before and
    /// the core it shows now count once more in the owner's file (I1: text he converted himself).
    case countConversion(typed: String, converted: String)
    /// D4 (P15): the same for a correction a learned rule made: the pair of the core as typed
    /// counts 0 again; no term is learned.
    case forgetConversion(typed: String)
    /// D6 step 4: convert the selected text.
    case convertSelection
    /// D7: flash the icon (and play the sound when it is on).
    case indicate
}

/// The session's answer to one event.
public struct SessionOutput: Equatable, Sendable {
    public let verdict: Verdict
    public let effects: [Effect]

    public init(verdict: Verdict, effects: [Effect]) {
        self.verdict = verdict
        self.effects = effects
    }
}
