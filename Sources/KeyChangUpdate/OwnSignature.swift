import Foundation
import Security

/// Who signed the running app: what an update has to meet (D17).
public enum OwnSignature {
    /// The running code's designated requirement as text: its bundle id and the owner's certificate (D8).
    public static func requirement() throws -> String {
        var running: SecCode?
        let own = try read(SecCodeCopySelf([], &running), running)
        var onDisk: SecStaticCode?
        let code = try read(SecCodeCopyStaticCode(own, [], &onDisk), onDisk)
        var designated: SecRequirement?
        let requirement = try read(SecCodeCopyDesignatedRequirement(code, [], &designated), designated)
        var text: CFString?
        return try read(SecRequirementCopyString(requirement, [], &text), text) as String
    }

    /// `value` is evaluated after the call of `status` has filled it.
    private static func read<Value>(_ status: OSStatus, _ value: @autoclosure () -> Value?) throws -> Value {
        guard status == errSecSuccess, let value = value() else { throw UpdateError.noOwnRequirement(status) }
        return value
    }
}
