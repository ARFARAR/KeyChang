/// A finished word as the session hands it to the Decider (architecture D3): its keystrokes, so the
/// Decider can render it in every other layout (D2), and what they really typed (D12).
public struct WordInput: Equatable, Sendable {
    public let keys: [Keystroke]
    /// The layout the word was typed in.
    public let layout: LayoutID
    public let context: DecisionContext
    /// What the word shows, one text per key, when an event gave one (D12); nil when `layout`'s table
    /// answers for every key.
    public let typed: [String]?

    public init(keys: [Keystroke], layout: LayoutID, context: DecisionContext, typed: [String]? = nil) {
        self.keys = keys
        self.layout = layout
        self.context = context
        self.typed = typed
    }
}
