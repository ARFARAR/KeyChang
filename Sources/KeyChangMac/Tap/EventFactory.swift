import Carbon.HIToolbox
import CoreGraphics
import KeyChangCore

/// The events KeyChang posts. A correction (D5) goes out as ordinary typing: backspaces, then one
/// key down/up pair per typed key with its own key code, its keystroke's modifiers and the one
/// character it must type (pitfalls K11), then the boundary key, then the sentinel; all tagged as
/// ours (I2). A replay of held keys (I5) is fresh and untagged, so the system types it in the
/// layout current now and the tap sees it as the user's input. A converted selection (D6 step 4)
/// is typed the same way as a correction, without backspaces or sentinel.
public struct EventFactory {
    /// The sentinel is a flagsChanged of Shift carrying the current flags: should it ever pass the
    /// tap, no modifier state changes.
    private static let sentinelKeyCode = CGKeyCode(kVK_Shift)
    /// Key down, then key up.
    private static let pressPhases = [true, false]
    /// One sentinel closes every correction.
    private static let sentinelCount = 1
    /// Carries a character no key of the layout types: an ordinary letter key, which apps take as
    /// plain typing and whose explicit character they insert.
    static let carrierKey = Keystroke(keyCode: UInt16(kVK_ANSI_A), shift: false, capsLock: false)

    private let source: CGEventSource?

    public init(source: CGEventSource?) {
        self.source = source
    }

    /// Posted in this order, the sentinel last. An event the system refuses to create is missing.
    public func events(for injection: Injection) -> [CGEvent] {
        var events: [CGEvent] = []
        for _ in 0..<injection.backspaces {
            events += press(CGKeyCode(kVK_Delete), flags: [], text: nil, tag: EventTag.injected)
        }
        for key in injection.keys {
            var flags: CGEventFlags = []
            if key.stroke.shift { flags.insert(.maskShift) }
            if key.stroke.capsLock { flags.insert(.maskAlphaShift) }
            events += press(key.stroke.keyCode, flags: flags, text: key.text, tag: EventTag.injected)
        }
        if let boundary = injection.boundary {
            events += press(boundary.keyCode, flags: CGEventFlags(rawValue: boundary.flags), text: nil, tag: EventTag.injected)
        }
        if let sentinel = CGEvent(keyboardEventSource: source, virtualKey: Self.sentinelKeyCode, keyDown: true) {
            sentinel.type = .flagsChanged
            sentinel.flags = CGEventSource.flagsState(.combinedSessionState)
            sentinel.setIntegerValueField(.eventSourceUserData, value: EventTag.sentinel(injection.id))
            events.append(sentinel)
        }
        return events
    }

    /// Each held key as a fresh down/up pair, in order; another program's text with its key (D12).
    public func events(replaying keys: [RawKey]) -> [CGEvent] {
        keys.flatMap { press($0.keyCode, flags: CGEventFlags(rawValue: $0.flags), text: $0.text, tag: EventTag.untagged) }
    }

    /// Text typed over the selection (D6 step 4): one tagged down/up pair per character, on the key
    /// that types it in `layout` when one does, else on `carrierKey`, each carrying its one
    /// character (K11). No sentinel: the session waits for nothing. The caller keeps newlines and
    /// other control characters out: a Return would send a chat message.
    public func events(typing text: String, on layout: any LayoutTable) -> [CGEvent] {
        precondition(SelectionText.isTypeable(text), "text with a newline or control character must not be typed")
        var events: [CGEvent] = []
        for character in text {
            let stroke = layout.keystroke(typing: character) ?? Self.carrierKey
            let flags: CGEventFlags = stroke.shift ? .maskShift : []
            events += press(stroke.keyCode, flags: flags, text: String(character), tag: EventTag.injected)
        }
        return events
    }

    /// How many events `events(typing:on:)` returns when the system creates every one of them.
    public static func eventCount(typing text: String) -> Int {
        text.count * pressPhases.count
    }

    /// ⌘C as ours, so the tap lets it pass (I2): the clipboard path of D6 step 4.
    public func copyEvents() -> [CGEvent] {
        press(CGKeyCode(kVK_ANSI_C), flags: .maskCommand, text: nil, tag: EventTag.injected)
    }

    /// How many events `copyEvents()` returns when the system creates every one of them.
    public static var copyEventCount: Int {
        pressPhases.count
    }

    /// How many events `events(for:)` returns when the system creates every one of them.
    public static func eventCount(for injection: Injection) -> Int {
        let presses = injection.backspaces + injection.keys.count + (injection.boundary == nil ? 0 : 1)
        return presses * pressPhases.count + sentinelCount
    }

    private func press(_ keyCode: CGKeyCode, flags: CGEventFlags, text: String?, tag: Int64) -> [CGEvent] {
        Self.pressPhases.compactMap { isDown in
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: isDown) else { return nil }
            event.flags = flags
            if let text {
                let units = Array(text.utf16)
                event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
            }
            event.setIntegerValueField(.eventSourceUserData, value: tag)
            return event
        }
    }
}
