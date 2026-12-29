/// The keys a layout table answers for (P4).
public enum LayoutKeys {
    /// macOS virtual key codes are 7-bit: every `kVK_` constant is below 0x80.
    public static let codes: Range<UInt16> = 0..<0x80
    /// kVK_ANSI_A 0x00 … kVK_ANSI_Grave 0x32: the main typing block.
    static let mainBlock: ClosedRange<UInt16> = 0x00...0x32
    /// kVK_ISO_Section 0x0A: inside the main block, but it exists only on ISO keyboards.
    static let isoSection: UInt16 = 0x0A

    /// Key codes in the order a reverse lookup tries them: the main block of an ANSI keyboard, then
    /// the ISO section key, then the rest (the keypad from kVK_ANSI_KeypadDecimal 0x41 on, and the
    /// keys that type nothing).
    static let lookupClasses: [[UInt16]] = [
        codes.filter { mainBlock.contains($0) && $0 != isoSection },
        [isoSection],
        codes.filter { !mainBlock.contains($0) },
    ]
}

public extension LayoutTable {
    /// The letters this layout types on any key of `LayoutKeys.codes`, plain or with Shift,
    /// lowercased: the alphabet of its languages' frequency lists (D3, D11, D13).
    var letters: Set<Character> {
        var letters = Set<Character>()
        for keyCode in LayoutKeys.codes {
            for shift in [false, true] {
                guard let text = render(Keystroke(keyCode: keyCode, shift: shift, capsLock: false)) else { continue }
                for character in text.lowercased() where character.isLetter { letters.insert(character) }
            }
        }
        return letters
    }
}

/// Character → the key that types it in one layout, built once from the layout's renders. The
/// live table and the snapshot table both build it here, so their reverse lookups agree. Keys are
/// ranked by class of `LayoutKeys.lookupClasses`, then unshifted before shifted, then lower key
/// code first; Caps Lock is never used, so a word typed back does not depend on its state.
public struct ReverseKeyTable: Sendable {
    private let strokes: [Character: Keystroke]

    public init(render: (Keystroke) throws -> String?) rethrows {
        var strokes: [Character: Keystroke] = [:]
        for keyClass in LayoutKeys.lookupClasses {
            // Unshifted pass first: within a class, a character two keys type maps to the one without Shift.
            for shift in [false, true] {
                for keyCode in keyClass {
                    let stroke = Keystroke(keyCode: keyCode, shift: shift, capsLock: false)
                    guard let text = try render(stroke), text.count == 1, let character = text.first,
                          strokes[character] == nil else { continue }
                    strokes[character] = stroke
                }
            }
        }
        self.strokes = strokes
    }

    public func keystroke(typing character: Character) -> Keystroke? {
        strokes[character]
    }
}
