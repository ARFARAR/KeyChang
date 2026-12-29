import AppKit

/// Every item of a pasteboard, each of its types as data, in order (architecture I7.3): taken
/// before the clipboard path's ⌘C and written back as soon as the copy is read, before any typing,
/// so the owner's copy survives. The self-test keeps the owner's pasteboard the same way.
public struct PasteboardSnapshot: Sendable {
    private let items: [[(type: NSPasteboard.PasteboardType, data: Data)]]
    /// Types an item listed but whose data its owner app did not hand out: they cannot come back.
    public let unreadableTypes: Int

    public init(of pasteboard: NSPasteboard) {
        var unreadable = 0
        items = (pasteboard.pasteboardItems ?? []).map { item in
            item.types.compactMap { type in
                guard let data = item.data(forType: type) else {
                    unreadable += 1
                    return nil
                }
                return (type, data)
            }
        }
        unreadableTypes = unreadable
    }

    /// Replaces the pasteboard's contents with the saved items; throws when the pasteboard refuses
    /// any of them.
    public func restore(to pasteboard: NSPasteboard) throws {
        pasteboard.clearContents()
        guard !items.isEmpty else { return }
        let restored = try items.map { saved in
            let item = NSPasteboardItem()
            for (type, data) in saved {
                guard item.setData(data, forType: type) else { throw PasteboardSnapshotError.itemRejected(type.rawValue) }
            }
            return item
        }
        guard pasteboard.writeObjects(restored) else { throw PasteboardSnapshotError.writeRejected(restored.count) }
    }
}

public enum PasteboardSnapshotError: Error, CustomStringConvertible {
    case itemRejected(String)
    case writeRejected(Int)

    public var description: String {
        switch self {
        case let .itemRejected(type):
            "a pasteboard item refused the saved data of type \(type)"
        case let .writeRejected(count):
            "the pasteboard refused the \(count) saved items"
        }
    }
}
