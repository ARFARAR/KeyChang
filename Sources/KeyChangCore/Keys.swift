/// One physical key press (architecture D2): the key, not the character, so the same press can be
/// rendered in any layout. The word buffer keeps it with the text its event typed (D12).
public struct Keystroke: Hashable, Sendable {
    public let keyCode: UInt16
    public let shift: Bool
    public let capsLock: Bool

    public init(keyCode: UInt16, shift: Bool, capsLock: Bool) {
        self.keyCode = keyCode
        self.shift = shift
        self.capsLock = capsLock
    }
}

/// An enabled keyboard layout, named by its input source id (`com.apple.keylayout.ABC`).
public struct LayoutID: Hashable, Sendable, CustomStringConvertible {
    public let rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

/// A language as the spell checker, the frequency lists and the word model name it ("ru", "en").
public struct Language: Hashable, Sendable, CustomStringConvertible {
    public let code: String

    public init(_ code: String) {
        self.code = code
    }

    public var description: String { code }
}

/// The characters of one layout (architecture D2, F4). KeyChangMac builds it from the system
/// layout data; tests build it from a snapshot of the same data.
public protocol LayoutTable {
    var id: LayoutID { get }
    var language: Language { get }

    /// What the keystroke types in this layout, exactly as the system would (Shift and Caps Lock
    /// included); nil when it types nothing printable.
    func render(_ stroke: Keystroke) -> String?

    /// The keystroke that types `character` in this layout; nil when no single key does.
    func keystroke(typing character: Character) -> Keystroke?

    /// Whether the key with ⌥ (and Shift) starts or types a letter: a dead key or a letter (D12).
    func typesAccent(_ keyCode: UInt16, shift: Bool) -> Bool
}

public extension LayoutTable {
    /// A table that does not know what ⌥ types: none of its keys is an accent.
    func typesAccent(_ keyCode: UInt16, shift: Bool) -> Bool { false }
}
