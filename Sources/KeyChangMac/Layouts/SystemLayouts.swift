import Carbon
import Foundation
import KeyChangCore

/// UnicodeUtilities.h: UCKeyTranslate takes the Carbon event modifiers shifted right by 8.
private let carbonModifierShift = 8
/// UnicodeUtilities.h: the most UniChars one UCKeyTranslate call may return.
private let maxTranslationLength = 255

/// The keyboard layouts enabled on this Mac (architecture F4, pitfalls K2): never typed-in maps.
public enum SystemLayouts {
    /// Every enabled, select-capable keyboard input source that carries Unicode key layout data,
    /// in the system's order; its language is the first of the source's languages. TIS is main
    /// thread only (TextInputSources.h). `keyboardType`: the keyboard the tables speak for; nil, as
    /// the app reads them, is the one typed on last. Their reverse lookup is built here, once: after
    /// typing moved to another keyboard, read them again to look a character up (pitfalls K37).
    @MainActor
    public static func enabled(keyboardType: UInt8? = nil) throws -> [SystemLayoutTable] {
        let filter = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as String,
            kTISPropertyInputSourceIsSelectCapable as String: true,
        ] as CFDictionary
        let sources = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource] ?? []
        let tables = try sources.compactMap { try table($0, keyboardType: keyboardType) }
        guard !tables.isEmpty else { throw SystemLayoutsError.noLayouts }
        return tables
    }

    /// The source's table; nil for a keyboard input source without layout data (an input method).
    @MainActor
    private static func table(_ source: TISInputSource, keyboardType: UInt8?) throws -> SystemLayoutTable? {
        guard let data = property(source, kTISPropertyUnicodeKeyLayoutData, as: CFData.self) else { return nil }
        guard let id = property(source, kTISPropertyInputSourceID, as: CFString.self) as String? else {
            throw SystemLayoutsError.missingProperty(kTISPropertyInputSourceID as String, layout: nil)
        }
        let languages = property(source, kTISPropertyInputSourceLanguages, as: CFArray.self) as? [String]
        guard let language = languages?.first else {
            throw SystemLayoutsError.missingProperty(kTISPropertyInputSourceLanguages as String, layout: id)
        }
        // A copy of the bytes: no TIS-owned object outlives this call.
        let layoutData = Data(bytes: CFDataGetBytePtr(data), count: CFDataGetLength(data))
        return try SystemLayoutTable(id: LayoutID(id), language: Language(language), layoutData: layoutData, keyboardType: keyboardType)
    }

    /// A TIS property as the type its header documents; nil when the source lacks it.
    @MainActor
    private static func property<T: AnyObject>(_ source: TISInputSource, _ key: CFString, as _: T.Type) -> T? {
        TISGetInputSourceProperty(source, key).map { Unmanaged<T>.fromOpaque($0).takeUnretainedValue() }
    }
}

/// Why the layouts of this Mac could not be read: a guessed table would type wrong words.
public enum SystemLayoutsError: Error, CustomStringConvertible {
    case noLayouts
    case missingProperty(String, layout: String?)
    case translationFailed(LayoutID, OSStatus)

    public var description: String {
        switch self {
        case .noLayouts:
            "no enabled, select-capable keyboard input source carries Unicode key layout data"
        case let .missingProperty(property, layout):
            "keyboard layout \(layout ?? "without an id") lacks \(property)"
        case let .translationFailed(layout, status):
            "UCKeyTranslate rejects the key layout data of \(layout): OSStatus \(status)"
        }
    }
}

/// One enabled layout, rendered by UCKeyTranslate over its own key layout data exactly as the
/// system types: Shift as the shift modifier, Caps Lock as the alpha-lock modifier, the keyboard
/// type given or else typed on last, dead keys off so that each key renders on its own (on only
/// where `typesAccent` looks for them).
public struct SystemLayoutTable: LayoutTable, Sendable {
    public let id: LayoutID
    public let language: Language
    private let layoutData: Data
    private let keyboardType: UInt8?
    private let reverse: ReverseKeyTable

    /// Throws when UCKeyTranslate rejects the data while the reverse table is built.
    init(id: LayoutID, language: Language, layoutData: Data, keyboardType: UInt8?) throws {
        self.id = id
        self.language = language
        self.layoutData = layoutData
        self.keyboardType = keyboardType
        reverse = try ReverseKeyTable { stroke in
            let result = Self.translate(stroke, in: layoutData, keyboardType: keyboardType)
            guard result.status == noErr else { throw SystemLayoutsError.translationFailed(id, result.status) }
            return Self.printable(result.text)
        }
    }

    public func render(_ stroke: Keystroke) -> String? {
        guard LayoutKeys.codes.contains(stroke.keyCode) else { return nil }
        let result = Self.translate(stroke, in: layoutData, keyboardType: keyboardType)
        // Creation proved the data translates; should a later call still fail, the key types nothing.
        return result.status == noErr ? Self.printable(result.text) : nil
    }

    public func keystroke(typing character: Character) -> Keystroke? {
        reverse.keystroke(typing: character)
    }

    /// A dead key types nothing yet and leaves its state behind; «ç» and «œ» come at once.
    public func typesAccent(_ keyCode: UInt16, shift: Bool) -> Bool {
        let stroke = Keystroke(keyCode: keyCode, shift: shift, capsLock: false)
        let result = Self.translate(stroke, option: true, in: layoutData, keyboardType: keyboardType)
        guard result.status == noErr else { return false }
        return result.text.isEmpty ? result.deadKeyState != 0 : result.text.contains(where: \.isLetter)
    }

    /// `option`: with ⌥ held and dead keys on.
    private static func translate(
        _ stroke: Keystroke,
        option: Bool = false,
        in layoutData: Data,
        keyboardType: UInt8?
    ) -> (status: OSStatus, text: String, deadKeyState: UInt32) {
        var modifiers: UInt32 = 0
        if stroke.shift { modifiers |= UInt32(shiftKey >> carbonModifierShift) }
        if stroke.capsLock { modifiers |= UInt32(alphaLock >> carbonModifierShift) }
        if option { modifiers |= UInt32(optionKey >> carbonModifierShift) }
        var deadKeyState: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: maxTranslationLength)
        let status = layoutData.withUnsafeBytes { bytes in
            bytes.withMemoryRebound(to: UCKeyboardLayout.self) { layout in
                UCKeyTranslate(
                    layout.baseAddress,
                    stroke.keyCode,
                    UInt16(kUCKeyActionDown),
                    modifiers,
                    UInt32(keyboardType ?? LMGetKbdType()),
                    option ? OptionBits() : OptionBits(1 << kUCKeyTranslateNoDeadKeysBit),
                    &deadKeyState,
                    maxTranslationLength,
                    &length,
                    &units
                )
            }
        }
        return (status, String(decoding: units.prefix(length), as: UTF16.self), deadKeyState)
    }

    /// Nil for output that types nothing printable: empty, or holding a control character.
    private static func printable(_ text: String) -> String? {
        text.isEmpty || text.unicodeScalars.contains { $0.properties.generalCategory == .control } ? nil : text
    }
}
