/// The owner's switch of the daily question for a new version (D17): on until the owner switches it off.
/// It reads the store on every access and keeps no copy.
struct UpdateSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    var isEnabled: Bool {
        store.flag(forKey: ShellConstants.checkForUpdatesKey) ?? ShellConstants.checkForUpdatesByDefault
    }

    func toggle() {
        store.setFlag(!isEnabled, forKey: ShellConstants.checkForUpdatesKey)
    }
}
