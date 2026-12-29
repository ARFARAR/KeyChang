/// The owner's switch for a sound on every correction (architecture D7): off unless he turned it
/// on from the menu. It reads the store on every access and keeps no copy.
struct SoundSetting {
    private let store: any FlagStore

    init(store: any FlagStore) {
        self.store = store
    }

    var isEnabled: Bool {
        store.flag(forKey: ShellConstants.soundKey) ?? ShellConstants.soundByDefault
    }

    func toggle() {
        store.setFlag(!isEnabled, forKey: ShellConstants.soundKey)
    }
}
