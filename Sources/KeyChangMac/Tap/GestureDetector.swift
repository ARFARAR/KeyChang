import Carbon.HIToolbox
import CoreGraphics

/// The gesture of architecture D6, double right ⌥: two presses of the right Option key within the
/// window, with no other key, modifier or click between them. The press after a gesture starts a
/// new pair. A class: its red test calls it inside `#expect`, whose expansion cannot mutate a value.
public final class GestureDetector {
    /// NX_DEVICERALTKEYMASK (IOLLEvent.h): set while the right ⌥ itself is down, whatever the left one does.
    private static let rightOptionDown = CGEventFlags(rawValue: UInt64(NX_DEVICERALTKEYMASK))

    private let window: Duration
    /// The first press of a pair still waiting for its second one.
    private var firstPress: ContinuousClock.Instant?

    public init(window: Duration) {
        self.window = window
    }

    /// True on the second press of a pair.
    public func flagsChanged(keyCode: UInt16, flags: CGEventFlags, at time: ContinuousClock.Instant) -> Bool {
        guard Int(keyCode) == kVK_RightOption else {
            firstPress = nil
            return false
        }
        // The release clears the device bit; it belongs to the pair.
        guard flags.contains(Self.rightOptionDown) else { return false }
        if let firstPress, time - firstPress <= window {
            self.firstPress = nil
            return true
        }
        firstPress = time
        return false
    }

    /// A key down or a click between the two presses.
    public func otherInput() {
        firstPress = nil
    }
}
