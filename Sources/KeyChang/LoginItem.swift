import ServiceManagement

/// What macOS keeps about the app as a login item (D18); the tests stand in for it.
protocol LoginItemService {
    var status: SMAppService.Status { get }
    func register() throws
    func unregister() throws
}

extension SMAppService: LoginItemService {}

/// The switch «Запускать при входе» (D18). macOS holds the one truth: KeyChang keeps no flag, so what is
/// switched off in System Settings is off in the menu too.
struct LoginItem {
    private let service: any LoginItemService
    private let openSettings: () -> Void

    /// `openSettings` opens System Settings at the login items.
    init(service: any LoginItemService, openSettings: @escaping () -> Void) {
        self.service = service
        self.openSettings = openSettings
    }

    var isEnabled: Bool {
        service.status == .enabled
    }

    /// Once switched off in System Settings, the item can be allowed only there: the settings open.
    func toggle() throws {
        guard !isEnabled else { return try service.unregister() }
        do {
            try service.register()
        } catch {
            // Waiting for the owner's approval, macOS may answer with an error or without: no failure either way.
            guard service.status == .requiresApproval else { throw error }
        }
        if service.status == .requiresApproval { openSettings() }
    }
}
