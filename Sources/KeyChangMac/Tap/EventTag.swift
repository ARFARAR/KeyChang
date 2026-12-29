import KeyChangCore

/// The marks KeyChang writes into `eventSourceUserData` of the events it posts (D5, I2): the tap
/// lets injected events pass untouched and takes a sentinel as the end of its correction. The
/// spike (`spikes/tap`) uses other marks, so neither takes the other's events for its own.
public enum EventTag {
    /// Every posted event but the sentinel and a replay; ASCII "KCIN".
    public static let injected: Int64 = 0x4B43_494E
    /// What an event nobody tagged carries: the user's keys and the replayed held keys (I5).
    public static let untagged: Int64 = 0
    /// High half of a sentinel's tag, ASCII "KCSE"; the low half carries its correction.
    private static let sentinelMark: Int64 = 0x4B43_5345
    /// A CorrectionID fills the low half.
    private static let idBits = Int64(UInt32.bitWidth)

    public static func sentinel(_ id: CorrectionID) -> Int64 {
        sentinelMark << idBits | Int64(id.rawValue)
    }

    /// The correction a sentinel's tag names; nil for any other tag.
    public static func correctionID(ofSentinel tag: Int64) -> CorrectionID? {
        guard tag >> idBits == sentinelMark else { return nil }
        return CorrectionID(UInt32(truncatingIfNeeded: tag))
    }
}
