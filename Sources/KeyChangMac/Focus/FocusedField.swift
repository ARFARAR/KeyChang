import ApplicationServices

/// Layer 2 of invariant I6 and the caret answer: what the system's focused element is — a password
/// field by its subrole, a list by its role — and whether the caret is at the start of the field, by
/// its selected range. Read only when the session asks; never the element's value or any text (I1).
@MainActor
struct FocusedField {
    enum Kind: Equatable {
        case password
        /// One of `listRoles`: letters there select a row, and Backspace may delete one.
        case list(role: String)
        /// `role` is nil when AX could not read it or the element has none.
        case other(role: String?)
        /// The focus or its subrole could not be read; the caller counts it, and it is not off limits.
        case unreadable(AXError)

        /// The role AX read; nil where it was not read (a password field, an unreadable focus) or none came.
        var role: String? {
            switch self {
            case .list(let role): role
            case .other(let role): role
            case .password, .unreadable: nil
            }
        }
    }

    /// One attribute query: its status and its value when that is a string.
    typealias Answer = (status: AXError, value: String?)

    /// Mail's message list and Finder's views are meant; which role each reports was not measured,
    /// the log will show it.
    static let listRoles: Set<String> = [kAXListRole, kAXTableRole, kAXOutlineRole, kAXBrowserRole, kAXGridRole]

    private let systemWide = AXUIElementCreateSystemWide()

    /// `timeout` bounds every AX query of this process (set on the system-wide element,
    /// AXUIElement.h) — the focus, its subrole, role and selected range — so no query holds the tap
    /// callback longer (`TapController.focusQueryTimeout` adds up one event's); throws when it cannot
    /// be set.
    init(timeout: Float) throws {
        let status = AXUIElementSetMessagingTimeout(systemWide, timeout)
        guard status == .success else { throw TapController.SetupError.messagingTimeoutNotSet(status) }
    }

    func kind() -> Kind {
        let focus = focusedElement()
        return Self.kind(
            focus: focus.status,
            subrole: { Self.string(kAXSubroleAttribute, of: focus.element) },
            role: { Self.string(kAXRoleAttribute, of: focus.element) }
        )
    }

    /// What AX's answers mean: `focus`, the system-wide query for the focused element; `subrole`,
    /// that element's subrole query, asked only when `focus` succeeded; `role`, its role query,
    /// asked only when the subrole is no password field's.
    static func kind(focus: AXError, subrole: () -> Answer, role: () -> Answer) -> Kind {
        // kAXErrorNoValue included: Electron apps answer it while a field has the focus (architecture
        // F12), so it is no proof that nothing has the focus.
        guard focus == .success else { return .unreadable(focus) }
        let (status, value) = subrole()
        switch status {
        case .success where value == kAXSecureTextFieldSubrole:
            // Whatever its role.
            return .password
        case .success, .noValue, .attributeUnsupported:
            // An element without a subrole is no password field; its role decides the rest.
            break
        default:
            return .unreadable(status)
        }
        // A role AX cannot read, or none at all, is no list.
        guard case (.success, let name?) = role() else { return .other(role: nil) }
        return listRoles.contains(name) ? .list(role: name) : .other(role: name)
    }

    /// Whether the caret is at the start of the focused field, from its selected range alone; nil
    /// when that cannot be read: no focused element, no such attribute, any AX error, a value that
    /// is no range.
    func caretAtStart() -> Bool? {
        guard let element = focusedElement().element else { return nil }
        var range: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success else {
            return nil
        }
        return Self.isAtStart(selectedRange: range)
    }

    /// `value`, a selected text range as AX hands it out: true when it starts at 0, a selection
    /// from there included (typing replaces it); nil when it is no AXValue of a CFRange.
    static func isAtStart(selectedRange value: CFTypeRef?) -> Bool? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        let axValue = value as! AXValue
        var range = CFRange()
        guard AXValueGetType(axValue) == .cfRange, AXValueGetValue(axValue, .cfRange, &range) else { return nil }
        return range.location == 0
    }

    /// The system's focused element; nil when AX gives none, or gives something that is no element.
    private func focusedElement() -> (status: AXError, element: AXUIElement?) {
        var focused: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(systemWide, kAXFocusedUIElementAttribute as CFString, &focused)
        guard status == .success, let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return (status, nil) }
        return (status, (focused as! AXUIElement))
    }

    /// `attribute` of `element` as a string; a missing element is a failed query.
    private static func string(_ attribute: String, of element: AXUIElement?) -> Answer {
        guard let element else { return (.failure, nil) }
        var value: CFTypeRef?
        let status = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (status, value as? String)
    }
}
