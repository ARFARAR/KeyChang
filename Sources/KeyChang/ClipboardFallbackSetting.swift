/// The owner's switch for the ⌘C fallback of D6 step 4 (architecture I7.3): off unless he turned
/// it on from the menu. It reads the store on every access and keeps no copy.
struct ClipboardFallbackSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    var isEnabled: Bool {
        store.flag(forKey: ShellConstants.clipboardFallbackKey) ?? ShellConstants.clipboardFallbackByDefault
    }

    func toggle() {
        store.setFlag(!isEnabled, forKey: ShellConstants.clipboardFallbackKey)
    }
}
