/// Selected text typed in the wrong layout, typed again in the next one (architecture D6 step 4).
public struct SelectionConversion: Equatable, Sendable {
    public let text: String
    /// The layout the selection was typed in.
    public let source: LayoutID
    /// The layout `text` is in: the one after `source` in the session's order.
    public let target: LayoutID
}

/// D6 step 4: every character goes through its key — the key that types it on the source layout,
/// rendered on the target layout; a character no key of the source types stays as it is.
public enum SelectionConverter {
    /// The source is the layout whose letters cover the most letters of `text`; the target is the
    /// layout after it, wrapping around. Nil when the text has no letters, no single layout types
    /// most of them, or nothing would change.
    public static func convert(_ text: String, layouts: [any LayoutTable]) -> SelectionConversion? {
        let letters = text.lowercased().filter(\.isLetter)
        guard !letters.isEmpty else { return nil }
        let covered = layouts.map { layout in
            let alphabet = layout.letters
            return letters.count { alphabet.contains($0) }
        }
        guard let most = covered.max(), covered.count(where: { $0 == most }) == 1,
              let index = covered.firstIndex(of: most) else { return nil }
        let source = layouts[index]
        let next = layouts.index(after: index)
        let target = layouts[next == layouts.endIndex ? layouts.startIndex : next]
        var converted = ""
        for character in text {
            if let stroke = source.keystroke(typing: character), let rendered = target.render(stroke) {
                converted += rendered
            } else {
                converted.append(character)
            }
        }
        guard converted != text else { return nil }
        return SelectionConversion(text: converted, source: source.id, target: target.id)
    }
}
