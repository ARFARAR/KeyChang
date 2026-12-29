/// What the tap counts for the unified log (P11): counts and timings only, never text (I1).
public struct TapMetrics: Sendable, CustomStringConvertible {
    /// Corrections started: automatic ones, gesture conversions and undos (D5, D6).
    public var corrections = 0
    public var settledBySentinel = 0
    /// The safety net: the sentinel did not come back in time, or the tap or layouts restarted.
    public var settledByDeadline = 0
    /// Sentinels of a correction already settled.
    public var staleSentinels = 0
    /// Held user keys posted again after a correction (I5).
    public var replayedKeys = 0
    /// Longest time from posting a correction to its sentinel, in milliseconds.
    public var longestCorrectionMs = 0.0
    /// The system disabled the tap (timeout or user input) and it was enabled again.
    public var tapRestarts = 0
    public var layoutRebuilds = 0
    /// The enabled layouts changed but could not be read: the engine and the session stayed.
    public var layoutReadFailures = 0
    public var ownLayoutSwitches = 0
    public var manualLayoutSwitches = 0
    public var layoutSwitchFailures = 0
    /// Letter keys whose event carried the text of another layout than the reported one; not used (D12, K39).
    public var textsOfAnotherLayout = 0
    /// Keys whose text no enabled layout types with them (D12): another program's text. Many of them
    /// while the owner types would mean the tables are wrong and nothing is corrected.
    public var foreignTexts = 0
    public var gestures = 0
    /// Words the owner sent to the glossary by undoing a correction (D4, D6).
    public var learnedWords = 0
    public var learnFailures = 0
    /// The owner's glossary file read again after he changed it (D4).
    public var glossaryReloads = 0
    /// D6 step 4: the gestures that asked to convert the selection; `SelectionMetrics` counts how
    /// each ended.
    public var selectionConversions = 0
    public var secureInputStarts = 0
    /// The session's focus questions answered "password" (I6): before a word's first letter, a
    /// Backspace that would bring a word back, or typing; Secure Input on or a password field by AX.
    public var passwordFieldWords = 0
    /// The session's focus questions answered "a list" while the owner keeps lists and tables off
    /// limits (I6).
    public var listFocusWords = 0
    public var focusUnreadable = 0
    /// The session's caret questions (the first letter of a word Backspace made partial) answered
    /// yes: the focused field's selected range starts at 0.
    public var caretAtFieldStart = 0
    /// Caret questions without a selected range to read (no focused element, none there, an AX
    /// error, no range): answered no.
    public var caretUnreadable = 0
    /// Events of a correction the system refused to create.
    public var eventCreationFailures = 0

    public var description: String {
        """
        corrections=\(corrections) settledBySentinel=\(settledBySentinel) settledByDeadline=\(settledByDeadline) \
        staleSentinels=\(staleSentinels) replayedKeys=\(replayedKeys) longestCorrectionMs=\(longestCorrectionMs) \
        tapRestarts=\(tapRestarts) layoutRebuilds=\(layoutRebuilds) layoutReadFailures=\(layoutReadFailures) \
        ownLayoutSwitches=\(ownLayoutSwitches) \
        manualLayoutSwitches=\(manualLayoutSwitches) layoutSwitchFailures=\(layoutSwitchFailures) \
        textsOfAnotherLayout=\(textsOfAnotherLayout) foreignTexts=\(foreignTexts) gestures=\(gestures) learnedWords=\(learnedWords) learnFailures=\(learnFailures) \
        glossaryReloads=\(glossaryReloads) selectionConversions=\(selectionConversions) secureInputStarts=\(secureInputStarts) \
        passwordFieldWords=\(passwordFieldWords) listFocusWords=\(listFocusWords) focusUnreadable=\(focusUnreadable) \
        caretAtFieldStart=\(caretAtFieldStart) caretUnreadable=\(caretUnreadable) \
        eventCreationFailures=\(eventCreationFailures)
        """
    }
}
