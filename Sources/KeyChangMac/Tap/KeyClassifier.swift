import Carbon.HIToolbox
import CoreGraphics
import KeyChangCore

/// What one key press means for the session (architecture "Модель сеанса", D3): the tap's half of
/// `KeyMeaning`. Modifiers come first, so ⌘Space is a shortcut and never a word boundary.
public struct KeyClassifier {
    /// Session model: a key with any of these is a shortcut, not text; ⌥ alone may type an accent (D12).
    private static let shortcutModifiers: CGEventFlags = [.maskCommand, .maskControl]
    /// D3, R7: Return and Enter end the word and never correct it.
    private static let wordEndKeys: Set<Int> = [kVK_Return, kVK_ANSI_KeypadEnter]
    /// D3, pitfalls K2: the only keys that end a word and may correct it.
    private static let boundaryKeys: Set<Int> = [kVK_Space, kVK_Tab]
    /// Session model: after these the caret is no longer right after the word.
    private static let caretKeys: Set<Int> = [
        kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End, kVK_PageUp, kVK_PageDown, kVK_Escape,
    ]
    /// Session model (owner's decision of 2026-11-17): after these the caret is next to text the
    /// session never saw, most likely inside a word being edited.
    private static let caretStepKeys: Set<Int> = [kVK_LeftArrow, kVK_RightArrow, kVK_ForwardDelete]

    /// `layout` is the layout the key was typed in: a key that types something there is
    /// a letter of the word, punctuation included (it is a letter on another layout, K2). `text`: what
    /// the event typed (`reading`), nil when only the table knows. `isRepeat`: the system repeats a key held down.
    public static func meaning(
        keyCode: UInt16,
        flags: CGEventFlags,
        layout: any LayoutTable,
        text: String? = nil,
        isRepeat: Bool = false
    ) -> KeyMeaning {
        let key = Int(keyCode)
        let stroke = keystroke(keyCode, flags)
        if !flags.isDisjoint(with: shortcutModifiers) { return .shortcut }
        if flags.contains(.maskAlternate) {
            return layout.typesAccent(keyCode, shift: stroke.shift) ? .accent(layout: layout.id) : .shortcut
        }
        // Another program's text on a key that does not type it, often a whole string, on any key:
        // taken for that key, or retyped by it, the string would be lost (D12).
        if isForeign(text, on: stroke, in: layout) { return .accent(layout: layout.id) }
        if wordEndKeys.contains(key) { return .wordEnd }
        if boundaryKeys.contains(key) { return .boundary }
        if key == kVK_Delete { return .backspace }
        if caretKeys.contains(key) { return .caretMove }
        if caretStepKeys.contains(key) { return .caretStep }
        guard let rendered = layout.render(stroke) else { return .other }
        // A letter held down opens the accent menu (D12); a held «.» types dots.
        if isRepeat, rendered.contains(where: \.isLetter) { return .accent(layout: layout.id) }
        return .letter(stroke, layout: layout.id, text: text)
    }

    /// The key press as the core keeps it.
    static func keystroke(_ keyCode: UInt16, _ flags: CGEventFlags) -> Keystroke {
        Keystroke(keyCode: keyCode, shift: flags.contains(.maskShift), capsLock: flags.contains(.maskAlphaShift))
    }

    /// Whether `text`, as `reading` kept it, is one the key does not type in `layout` (D12).
    static func isForeign(_ text: String?, on stroke: Keystroke, in layout: any LayoutTable) -> Bool {
        text.map { $0 != layout.render(stroke) } ?? false
    }

    /// An event's text (D12); nil when the key typed none: empty (a dead key), or the one character a
    /// key without text carries — a control character, or a function key's own (private use, U+F700 and
    /// up). A longer string is a program's, whatever is in it.
    static func typedText(_ units: [UniChar]) -> String? {
        let text = String(decoding: units, as: UTF16.self)
        guard let first = text.unicodeScalars.first else { return nil }
        let typesNoText = [.control, .privateUse].contains(first.properties.generalCategory)
        return text.unicodeScalars.count == 1 && typesNoText ? nil : text
    }

    /// D12: the text to keep for a key typed in the `reported` layout: its own, or a program's that no
    /// layout types with this key. Nil, the table answers, for a text of the same key in another state: with
    /// other Shift and Caps Lock (synthetic events, our replays of held keys), or `ofAnotherLayout`, as the
    /// real keyboard's events go on carrying after a correction switched the layout (K39).
    static func reading(
        _ text: String?,
        of stroke: Keystroke,
        reported: any LayoutTable,
        among layouts: [any LayoutTable]
    ) -> (text: String?, ofAnotherLayout: Bool) {
        guard let text, text != reported.render(stroke) else { return (text, false) }
        func typesWithThisKey(_ layout: any LayoutTable) -> Bool {
            [(false, false), (true, false), (false, true), (true, true)].contains { shift, capsLock in
                layout.render(Keystroke(keyCode: stroke.keyCode, shift: shift, capsLock: capsLock)) == text
            }
        }
        if typesWithThisKey(reported) { return (nil, false) }
        return layouts.contains(where: typesWithThisKey) ? (nil, true) : (text, false)
    }
}
