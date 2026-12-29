/// I6: the answer to the session's `focusIsOffLimits`. Secure Input on (layer 1, seen before the
/// one-second poll notices it) is a password field without AX; else the focused element decides
/// (layer 2): a password field always, a list while the owner keeps lists and tables off limits.
/// AX is asked for KeyChang's own windows too (the self-test's), on the main thread the tap
/// callback runs on (pitfalls K17); its password field holds Secure Input, which answers first.
@MainActor
struct OffLimitsFocus {
    let secureInput: @MainActor () -> Bool
    let kind: @MainActor () -> FocusedField.Kind

    /// Whether the focus is off limits, with what AX read (nil when Secure Input answered).
    /// `skippingLists`: the owner's switch. Counts every password field in `passwordFieldWords`,
    /// every list kept off limits in `listFocusWords`, and in `focusUnreadable` every focus AX
    /// could not read, which answers no.
    func answer(skippingLists: Bool, counting metrics: inout TapMetrics) -> (offLimits: Bool, kind: FocusedField.Kind?) {
        guard !secureInput() else {
            metrics.passwordFieldWords += 1
            return (true, nil)
        }
        let kind = kind()
        switch kind {
        case .password:
            metrics.passwordFieldWords += 1
            return (true, kind)
        case .list where skippingLists:
            metrics.listFocusWords += 1
            return (true, kind)
        case .list, .other:
            return (false, kind)
        case .unreadable:
            metrics.focusUnreadable += 1
            return (false, kind)
        }
    }
}
