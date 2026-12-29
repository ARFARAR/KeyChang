import AppKit
import ApplicationServices
import Carbon
import KeyChangCore
import os

/// D6 step 4: converts the focused element's selected text to the next layout, outside the tap
/// callback. The AX path replaces the selection through `kAXSelectedTextAttribute` without the
/// clipboard (I7.3); where the app ignores the set, the converted text is typed over the selection.
/// Only where AX cannot read the selection at all (Electron, F12), and only when the owner turned
/// the fallback on, does ⌘C copy it; the owner's pasteboard is written back as soon as the copy is
/// read, before any typing. Text is typed only while the focus is still where the selection was
/// read (`SelectionTyping`). AX calls to other apps run on a serial queue of its own, so the main
/// thread keeps serving the tap; calls to this process's own windows (the self-test's) run on the
/// calling main thread (pitfalls K17). Logs counts only (I1).
@MainActor
public final class SelectionService {
    /// Electron's switch for its accessibility tree; other apps refuse it, and that is ignored.
    private nonisolated static let manualAccessibilityAttribute = "AXManualAccessibility"
    /// An app may apply the set after it answered (assumption, not measured; P11 tunes it): the
    /// selection is read again only after this.
    private static let setSettle = DispatchTimeInterval.milliseconds(100)
    /// After ⌘C the pasteboard is polled up to copyPolls times, copyPollInterval apart (500 ms): a
    /// responsive app copies well within it (assumption, P11 tunes it), and the owner waits no longer.
    private static let copyPollInterval = DispatchTimeInterval.milliseconds(10)
    private static let copyPolls = 50
    /// The unified log's category of this service, next to the tap's.
    private static let logCategory = "selection"
    /// Fixed reasons for the log; never the text itself (I1).
    private static let untypeable = "a newline or control character cannot be typed"
    private static let eventsMissing = "events could not be created"
    private static let setUnknown = "the AX set failed and the selection changed or is unreadable"
    private static let copiedNoText = "the copy holds no text"
    private static let copiedNewline = "the copy holds a newline"
    private static let noReceiver = "no frontmost application to copy from"
    private static let tapStopped = "the tap stopped"

    public private(set) var metrics = SelectionMetrics()
    /// The owner's switch for the ⌘C fallback (I7.3): off by default, as our copy lands in
    /// clipboard history and Universal Clipboard; the app sets it from its flag store.
    public var clipboardFallbackEnabled = false
    /// The self-test's switch: skip AX and take the clipboard path.
    public var forcesClipboard = false

    private let factory: EventFactory
    private let log: Logger
    private let queue: DispatchQueue
    private var running = false
    /// Set by `stop()`: nothing is set through AX or posted any more.
    private var stopped = false

    init(factory: EventFactory, subsystem: String) {
        self.factory = factory
        log = Logger(subsystem: subsystem, category: Self.logCategory)
        queue = DispatchQueue(label: "\(subsystem).\(Self.logCategory)")
    }

    /// The tap stopped: from now on nothing is set through AX or posted, not even by a conversion
    /// still running.
    func stop() {
        stopped = true
    }

    /// The conversion when the text on screen changed; nil when nothing was done.
    func convert(layouts: [any LayoutTable]) async -> SelectionConversion? {
        guard !running else {
            record(.busy)
            return nil
        }
        running = true
        let outcome = await run(layouts)
        running = false
        record(outcome)
        return outcome.conversion
    }

    private func run(_ layouts: [any LayoutTable]) async -> Outcome {
        guard !forcesClipboard else { return await viaClipboard(layouts, read: nil) }
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        switch await onQueue({ Self.focusedSelection(frontmost: frontmost) }) {
        case .password:
            return .passwordField
        case let .unreadable(error, element):
            log.notice("selection unreadable through AX error=\(error.rawValue); clipboard path")
            return await viaClipboard(layouts, read: element)
        case let .text(original, element):
            return await viaAX(original, element, readIn: frontmost, layouts)
        }
    }

    // MARK: AX path

    private func viaAX(
        _ original: String,
        _ element: FocusedElement,
        readIn frontmost: pid_t?,
        _ layouts: [any LayoutTable]
    ) async -> Outcome {
        guard !original.isEmpty else { return .empty }
        guard let conversion = SelectionConverter.convert(original, layouts: layouts) else { return .unconvertible }
        let converted = conversion.text
        guard !stopped else { return .gaveUp(Self.tapStopped) }
        let setStatus = await onQueue { Self.setSelectedText(converted, of: element) }
        await Self.pause(Self.setSettle)
        let after = await onQueue { Self.selectedText(of: element) }
        if after.text == original {
            // The app ignored the set: typed over, into the element it was read in only.
            let focus = await onQueue { Self.focusNow() }
            return typeOver(conversion, layouts, readIn: frontmost, read: element, focus: focus) ?? .typedOver(conversion)
        }
        return setStatus == .success ? .axSet(conversion) : .gaveUp(Self.setUnknown)
    }

    // MARK: Clipboard path (I7.3: off unless the owner turned it on)

    /// `read`: the focused element AX gave when the selection was read, nil when it gave none.
    private func viaClipboard(_ layouts: [any LayoutTable], read: FocusedElement?) async -> Outcome {
        guard clipboardFallbackEnabled else { return .clipboardDisabled }
        // A password prompt may hold the focus: nothing is copied out of it.
        guard !IsSecureEventInputEnabled() else { return .secureInput }
        guard let receiver = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return .gaveUp(Self.noReceiver)
        }
        let pasteboard = NSPasteboard.general
        let saved = PasteboardSnapshot(of: pasteboard)
        metrics.unsavedPasteboardTypes += saved.unreadableTypes
        let before = pasteboard.changeCount
        let copy = factory.copyEvents()
        guard copy.count == EventFactory.copyEventCount else { return .gaveUp(Self.eventsMissing) }
        guard !stopped else { return .gaveUp(Self.tapStopped) }
        post(copy)
        let copied = await copied(since: before, on: pasteboard)
        // Nothing was selected, and nothing was written: nothing to restore.
        guard pasteboard.changeCount != before else { return .empty }
        // Only our ⌘C's one write, still in the app it went to, and nothing written since it was read.
        let ours = copied.changeCount == before + 1 && pasteboard.changeCount == copied.changeCount
            && NSWorkspace.shared.frontmostApplication?.processIdentifier == receiver
        // At once, before any typing: the selection sits on the pasteboard as briefly as possible.
        restore(saved, to: pasteboard)
        guard ours else { return .pasteboardRaced }
        guard let text = copied.text else { return .gaveUp(Self.copiedNoText) }
        // A single trailing newline is how VS Code and Cursor copy the line when nothing is
        // selected; several lines cannot be typed safely either.
        guard !text.contains(where: \.isNewline) else { return .gaveUp(Self.copiedNewline) }
        guard let conversion = SelectionConverter.convert(text, layouts: layouts) else { return .unconvertible }
        // Nil when AX gives no focused element: then only a selection read without an element is
        // typed, unchecked, as the owner switched the path on.
        let focus = await onQueue { Self.focusNow() }
        return typeOver(conversion, layouts, readIn: receiver, read: read, focus: focus)
            ?? .clipboard(conversion, checked: focus != nil)
    }

    /// Waits for ⌘C to land: the change count and the text the pasteboard held right after it.
    private func copied(since before: Int, on pasteboard: NSPasteboard) async -> (changeCount: Int, text: String?) {
        for _ in 0..<Self.copyPolls {
            let count = pasteboard.changeCount
            if count != before, let text = pasteboard.string(forType: .string) { return (count, text) }
            await Self.pause(Self.copyPollInterval)
        }
        let count = pasteboard.changeCount
        return (count, count == before ? nil : pasteboard.string(forType: .string))
    }

    private func restore(_ saved: PasteboardSnapshot, to pasteboard: NSPasteboard) {
        do {
            try saved.restore(to: pasteboard)
        } catch {
            metrics.restoreFailures += 1
            log.error("the owner's pasteboard was not restored: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Typing

    /// Types the converted text over the selection (K11) when `SelectionTyping` finds the focus
    /// still where the selection was read: in the app `readIn`, in the element `read` (nil when AX
    /// gave none); `focus` is AX's focused element just read. Nil when it typed, else the
    /// outcome. Nothing awaits between the check and the post.
    private func typeOver(
        _ conversion: SelectionConversion,
        _ layouts: [any LayoutTable],
        readIn: pid_t?,
        read: FocusedElement?,
        focus: SelectionTyping.Focus<FocusedElement>?
    ) -> Outcome? {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        switch SelectionTyping.verdict(
            secureInput: IsSecureEventInputEnabled(), readIn: readIn, frontmost: frontmost, read: read, focus: focus
        ) {
        case .type: break
        case .focusMoved: return .focusMoved
        case .notEditable: return .notEditable
        }
        guard SelectionText.isTypeable(conversion.text) else { return .gaveUp(Self.untypeable) }
        guard let target = layouts.first(where: { $0.id == conversion.target }) else {
            preconditionFailure("the conversion's target \(conversion.target) is not one of the layouts it came from")
        }
        let events = factory.events(typing: conversion.text, on: target)
        guard events.count == EventFactory.eventCount(typing: conversion.text) else { return .gaveUp(Self.eventsMissing) }
        guard !stopped else { return .gaveUp(Self.tapStopped) }
        post(events)
        return nil
    }

    private func post(_ events: [CGEvent]) {
        for event in events { event.post(tap: .cghidEventTap) }
    }

    private func record(_ outcome: Outcome) {
        switch outcome {
        case .axSet: metrics.axSet += 1
        case .typedOver: metrics.typedOver += 1
        case .clipboard: metrics.clipboard += 1
        case .empty: metrics.empty += 1
        case .unconvertible: metrics.unconvertible += 1
        case .passwordField: metrics.passwordField += 1
        case .notEditable: metrics.notEditable += 1
        case .focusMoved: metrics.focusMoved += 1
        case .clipboardDisabled: metrics.clipboardDisabled += 1
        case .secureInput: metrics.secureInput += 1
        case .pasteboardRaced: metrics.pasteboardRaced += 1
        case .gaveUp: metrics.gaveUp += 1
        case .busy: metrics.busy += 1
        }
        log.notice("""
            selection outcome=\(outcome.name, privacy: .public) detail=\(outcome.detail ?? "none", privacy: .public) \
            \(self.metrics.description, privacy: .public)
            """)
    }

    // MARK: The AX queue

    /// Runs `work` on the AX queue while the main actor stays free.
    private func onQueue<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        // AX calls on our own windows (only when we are frontmost: the self-test) run in-process on
        // the calling thread and edit AppKit views, so they stay on the main thread; from the queue
        // they deadlocked against text layout (pitfalls K17). Other apps answer over IPC.
        if NSApp.isActive { return work() }
        return await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: work()) }
        }
    }

    private static func pause(_ interval: DispatchTimeInterval) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.asyncAfter(deadline: .now() + interval) { continuation.resume() }
        }
    }

    private nonisolated static func focusedSelection(frontmost: pid_t?) -> FocusedSelection {
        if let frontmost {
            _ = AXUIElementSetAttributeValue(
                AXUIElementCreateApplication(frontmost),
                manualAccessibilityAttribute as CFString,
                kCFBooleanTrue
            )
        }
        let focused = focusedElement()
        guard let element = focused.element else { return .unreadable(focused.status, nil) }
        // I6: the selection of a password field is never read.
        if isPasswordField(element) { return .password }
        let selected = selectedText(of: element)
        guard let text = selected.text else { return .unreadable(selected.status, element) }
        return .text(text, element)
    }

    /// The system's focused element right before typing; nil when AX gives none.
    private nonisolated static func focusNow() -> SelectionTyping.Focus<FocusedElement>? {
        guard let element = focusedElement().element else { return nil }
        return SelectionTyping.Focus(element: element, isPassword: isPasswordField(element), takesText: acceptsText(element))
    }

    /// Whether AX reports the element as a password field (I6).
    private nonisolated static func isPasswordField(_ element: FocusedElement) -> Bool {
        var subrole: CFTypeRef?
        return AXUIElementCopyAttributeValue(element.element, kAXSubroleAttribute as CFString, &subrole) == .success
            && subrole as? String == kAXSecureTextFieldSubrole
    }

    /// The system's focused element; nil with the reason when AX gives none.
    private nonisolated static func focusedElement() -> (status: AXError, element: FocusedElement?) {
        var focused: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(
            AXUIElementCreateSystemWide(),
            kAXFocusedUIElementAttribute as CFString,
            &focused
        )
        guard status == .success else { return (status, nil) }
        guard let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return (.failure, nil) }
        return (status, FocusedElement(element: focused as! AXUIElement))
    }

    /// The element's selected text; nil with the reason when it cannot be read.
    private nonisolated static func selectedText(of element: FocusedElement) -> (status: AXError, text: String?) {
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element.element, kAXSelectedTextAttribute as CFString, &value)
        guard status == .success else { return (status, nil) }
        guard let value, CFGetTypeID(value) == CFStringGetTypeID() else { return (.failure, nil) }
        return (status, value as? String)
    }

    /// Whether the element takes text: its selected text or its value can be set.
    private nonisolated static func acceptsText(_ element: FocusedElement) -> Bool {
        [kAXSelectedTextAttribute, kAXValueAttribute].contains { attribute in
            var settable = DarwinBoolean(false)
            let status = AXUIElementIsAttributeSettable(element.element, attribute as CFString, &settable)
            return status == .success && settable.boolValue
        }
    }

    private nonisolated static func setSelectedText(_ text: String, of element: FocusedElement) -> AXError {
        AXUIElementSetAttributeValue(element.element, kAXSelectedTextAttribute as CFString, text as CFString)
    }
}

/// What may be typed key by key (D6 step 4): no newline and no other control character — a Return
/// would send a chat message, a Tab would move the focus.
enum SelectionText {
    static func isTypeable(_ text: String) -> Bool {
        !text.contains { character in
            character.isNewline || character.unicodeScalars.contains { $0.properties.generalCategory == .control }
        }
    }
}

/// The last look before a converted selection is typed over the old one (D6 step 4, I6): its keys
/// go only where the selection was read — a Tab or a click in between would send them elsewhere.
enum SelectionTyping {
    enum Verdict: Equatable {
        case type
        /// Secure Input is on, another app is frontmost, another element has the focus, or the
        /// focus is a password field.
        case focusMoved
        /// The focused element takes no text: on a read-only page the typed characters would be
        /// shortcuts (Gmail's j and k).
        case notEditable
    }

    /// The system's focused element right before typing.
    struct Focus<Element: Equatable & Sendable>: Sendable {
        let element: Element
        let isPassword: Bool
        let takesText: Bool
    }

    /// `readIn`: the frontmost app when the selection was read. `read`: the focused element AX gave
    /// then, nil when it gave none (or the self-test forced the clipboard path). `focus`: the
    /// focused element now, nil when AX gives none — then only a selection read without an element
    /// is typed, unchecked, as the owner switched the clipboard path on.
    static func verdict<Element>(
        secureInput: Bool,
        readIn: pid_t?,
        frontmost: pid_t?,
        read: Element?,
        focus: Focus<Element>?
    ) -> Verdict {
        guard !secureInput, let frontmost, frontmost == readIn else { return .focusMoved }
        guard let focus else { return read == nil ? .type : .focusMoved }
        if let read, read != focus.element { return .focusMoved }
        guard !focus.isPassword else { return .focusMoved }
        return focus.takesText ? .type : .notEditable
    }
}

/// What the selection conversions came to, for the unified log (P11): counts only, never text
/// (I1). Every gesture that asks for one ends in exactly one outcome count.
public struct SelectionMetrics: Sendable, CustomStringConvertible {
    /// The AX set replaced the selection (I7.3).
    public var axSet = 0
    /// The app ignored the AX set: the converted text was typed over the selection.
    public var typedOver = 0
    /// AX could not read the selection: copied by ⌘C, the pasteboard written back, typed over.
    public var clipboard = 0
    /// Nothing was selected.
    public var empty = 0
    /// The selection holds nothing to convert.
    public var unconvertible = 0
    /// The focus is a password field: its selection is not read (I6).
    public var passwordField = 0
    /// The focused element takes no text (the app ignored the AX set, or the selection was
    /// copied): nothing was typed.
    public var notEditable = 0
    /// Right before typing, Secure Input was on, or the frontmost app or the focused element was no
    /// longer the one the selection was read in, or the focus was a password field: nothing was typed.
    public var focusMoved = 0
    /// AX could not read the selection and the owner has not turned the ⌘C fallback on (I7.3).
    public var clipboardDisabled = 0
    /// Secure Input was on: no ⌘C (I7.3).
    public var secureInput = 0
    /// After ⌘C the pasteboard changed more than once or the frontmost app changed: the copy was
    /// not taken, the pasteboard written back.
    public var pasteboardRaced = 0
    /// Text that cannot be typed safely, a copy without text, an AX set of unknown effect, events
    /// the system refused to create.
    public var gaveUp = 0
    /// A gesture while a conversion was still running.
    public var busy = 0
    /// The pasteboard did not take the owner's items back.
    public var restoreFailures = 0
    /// Types of the owner's pasteboard whose data could not be saved before ⌘C.
    public var unsavedPasteboardTypes = 0

    public var outcomes: Int {
        axSet + typedOver + clipboard + empty + unconvertible + passwordField + notEditable + focusMoved
            + clipboardDisabled + secureInput + pasteboardRaced + gaveUp + busy
    }

    public var description: String {
        """
        selectionAXSet=\(axSet) selectionTypedOver=\(typedOver) selectionClipboard=\(clipboard) \
        selectionEmpty=\(empty) selectionUnconvertible=\(unconvertible) \
        selectionPasswordField=\(passwordField) selectionNotEditable=\(notEditable) \
        selectionFocusMoved=\(focusMoved) \
        selectionClipboardDisabled=\(clipboardDisabled) selectionSecureInput=\(secureInput) \
        selectionPasteboardRaced=\(pasteboardRaced) selectionGaveUp=\(gaveUp) selectionBusy=\(busy) \
        selectionRestoreFailures=\(restoreFailures) selectionUnsavedPasteboardTypes=\(unsavedPasteboardTypes)
        """
    }
}

private enum Outcome {
    case axSet(SelectionConversion)
    case typedOver(SelectionConversion)
    /// `checked`: AX gave the focused element and it takes text.
    case clipboard(SelectionConversion, checked: Bool)
    case empty
    case unconvertible
    case passwordField
    case notEditable
    case focusMoved
    case clipboardDisabled
    case secureInput
    case pasteboardRaced
    case gaveUp(String)
    case busy

    /// AX gave no focused element to ask whether it takes text: the owner's live checks look for
    /// this in the log.
    static let typedUnchecked = "typed over without an editability check: no AX element to ask"
    static let typedChecked = "typed over after the focused element was found editable"

    var conversion: SelectionConversion? {
        switch self {
        case let .axSet(conversion), let .typedOver(conversion), let .clipboard(conversion, _): conversion
        case .empty, .unconvertible, .passwordField, .notEditable, .focusMoved, .clipboardDisabled, .secureInput,
             .pasteboardRaced, .gaveUp, .busy: nil
        }
    }

    /// The reason for giving up, or what the log must flag about the outcome.
    var detail: String? {
        switch self {
        case let .gaveUp(reason): reason
        case let .clipboard(_, checked): checked ? Self.typedChecked : Self.typedUnchecked
        case .axSet, .typedOver, .empty, .unconvertible, .passwordField, .notEditable, .focusMoved, .clipboardDisabled,
             .secureInput, .pasteboardRaced, .busy: nil
        }
    }

    var name: String {
        switch self {
        case .axSet: "axSet"
        case .typedOver: "typedOver"
        case .clipboard: "clipboard"
        case .empty: "empty"
        case .unconvertible: "unconvertible"
        case .passwordField: "passwordField"
        case .notEditable: "notEditable"
        case .focusMoved: "focusMoved"
        case .clipboardDisabled: "clipboardDisabled"
        case .secureInput: "secureInput"
        case .pasteboardRaced: "pasteboardRaced"
        case .gaveUp: "gaveUp"
        case .busy: "busy"
        }
    }
}

private enum FocusedSelection: Sendable {
    case text(String, FocusedElement)
    case password
    /// The selection cannot be read; the focused element when AX gave one.
    case unreadable(AXError, FocusedElement?)
}

/// The focused element between the AX queue and the main actor: an AXUIElement is an immutable CF
/// reference whose retain count is thread-safe, and AX is called with it from one place at a time:
/// the AX queue, or the main thread while KeyChang itself is frontmost (pitfalls K17). Two are
/// equal when they name the same UI element (CFEqual), whichever reference AX handed out.
private struct FocusedElement: @unchecked Sendable, Equatable {
    let element: AXUIElement

    static func == (lhs: FocusedElement, rhs: FocusedElement) -> Bool {
        CFEqual(lhs.element, rhs.element)
    }
}
