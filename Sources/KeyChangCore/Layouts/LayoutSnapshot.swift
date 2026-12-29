/// What one layout types on every key of `LayoutKeys.codes`, with and without Shift and Caps
/// Lock (architecture D2, F4): core tests build their tables from these instead of the live
/// system. The fixtures in `Tests/KeyChangCoreTests/Fixtures/layouts` come from
/// `make layout-snapshot`.
public struct LayoutSnapshot: Codable, Equatable, Sendable {
    public let id: LayoutID
    public let language: Language
    /// One entry per key code of `LayoutKeys.codes`, in key code order.
    private let keys: [KeyRenders]

    public init(of table: any LayoutTable) {
        id = table.id
        language = table.language
        keys = LayoutKeys.codes.map { KeyRenders(keyCode: $0, table: table) }
    }

    func render(_ stroke: Keystroke) -> String? {
        guard LayoutKeys.codes.contains(stroke.keyCode) else { return nil }
        return keys[Int(stroke.keyCode - LayoutKeys.codes.lowerBound)].render(stroke)
    }

    private enum CodingKeys: String, CodingKey {
        case id, language, keys
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = LayoutID(try container.decode(String.self, forKey: .id))
        language = Language(try container.decode(String.self, forKey: .language))
        keys = try container.decode([KeyRenders].self, forKey: .keys)
        guard keys.map(\.keyCode) == Array(LayoutKeys.codes) else {
            throw DecodingError.dataCorruptedError(
                forKey: .keys,
                in: container,
                debugDescription: "a layout snapshot lists every key code of \(LayoutKeys.codes) once, in order"
            )
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id.rawValue, forKey: .id)
        try container.encode(language.code, forKey: .language)
        try container.encode(keys, forKey: .keys)
    }
}

/// What one key types under each Shift / Caps Lock combination; nil types nothing printable.
private struct KeyRenders: Codable, Equatable, Sendable {
    let keyCode: UInt16
    let plain: String?
    let shift: String?
    let capsLock: String?
    let shiftCapsLock: String?

    init(keyCode: UInt16, table: any LayoutTable) {
        self.keyCode = keyCode
        plain = table.render(Keystroke(keyCode: keyCode, shift: false, capsLock: false))
        shift = table.render(Keystroke(keyCode: keyCode, shift: true, capsLock: false))
        capsLock = table.render(Keystroke(keyCode: keyCode, shift: false, capsLock: true))
        shiftCapsLock = table.render(Keystroke(keyCode: keyCode, shift: true, capsLock: true))
    }

    func render(_ stroke: Keystroke) -> String? {
        switch (stroke.shift, stroke.capsLock) {
        case (false, false): plain
        case (true, false): shift
        case (false, true): capsLock
        case (true, true): shiftCapsLock
        }
    }
}

/// A `LayoutTable` answered from a snapshot exactly as the live table it was taken from answers.
public struct SnapshotLayoutTable: LayoutTable, Sendable {
    private let snapshot: LayoutSnapshot
    private let reverse: ReverseKeyTable

    public init(_ snapshot: LayoutSnapshot) {
        self.snapshot = snapshot
        reverse = ReverseKeyTable(render: snapshot.render)
    }

    public var id: LayoutID { snapshot.id }
    public var language: Language { snapshot.language }

    public func render(_ stroke: Keystroke) -> String? {
        snapshot.render(stroke)
    }

    public func keystroke(typing character: Character) -> Keystroke? {
        reverse.keystroke(typing: character)
    }
}
