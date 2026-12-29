import Foundation

/// A version of KeyChang, "0.4" or a release's tag "v0.4": numbers and dots, nothing else. Compared by
/// the numbers; one that is missing is 0.
public struct AppVersion: Comparable, CustomStringConvertible, Sendable {
    /// The version as it was written, without the "v".
    public let description: String
    /// Without the zeros at the end, so "1.0" is "1".
    private let numbers: [Int]

    public init?(_ text: String) {
        let written = text.hasPrefix("v") ? String(text.dropFirst()) : text
        var numbers: [Int] = []
        for part in written.split(separator: ".", omittingEmptySubsequences: false) {
            // `Int` alone would take a sign; it answers nil to no digits and to a number too large.
            guard part.utf8.allSatisfy((UInt8(ascii: "0")...UInt8(ascii: "9")).contains), let number = Int(part) else { return nil }
            numbers.append(number)
        }
        while numbers.last == 0 { numbers.removeLast() }
        self.numbers = numbers
        description = written
    }

    public static func == (one: AppVersion, other: AppVersion) -> Bool {
        one.numbers == other.numbers
    }

    public static func < (one: AppVersion, other: AppVersion) -> Bool {
        one.numbers.lexicographicallyPrecedes(other.numbers)
    }
}
