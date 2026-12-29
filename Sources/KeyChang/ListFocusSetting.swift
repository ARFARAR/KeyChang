/// The owner's switch «Не исправлять в списках и таблицах» (I6): lists and tables are off limits
/// unless he turned it off from the menu. It reads the store on every access and keeps no copy.
struct ListFocusSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    var isEnabled: Bool {
        store.flag(forKey: ShellConstants.skipListsAndTablesKey) ?? ShellConstants.skipListsAndTablesByDefault
    }

    func toggle() {
        store.setFlag(!isEnabled, forKey: ShellConstants.skipListsAndTablesKey)
    }
}
