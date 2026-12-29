import AppKit
import KeyChangUpdate
import os

/// The app's side of D17: it tells `UpdateFlow` the time and what happened, runs the effects it answers with,
/// and hands the keyboard over to the new version. The network and the swap are `KeyChangUpdate`'s, off the
/// main thread.
@MainActor
final class Updates {
    /// The updates' log, under the app's bundle id that `make log` filters on.
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName, category: "update")

    private var flow: UpdateFlow
    private let current: AppVersion
    private let feed: URL
    private let releasesPage: URL
    private let offerChanged: @MainActor () -> Void
    private let stopTap: @MainActor () -> Void
    private let startTap: @MainActor () -> Void

    /// `offerChanged`: the menu has something else to say. `stopTap` and `startTap`: two versions never listen
    /// to the keyboard at once, so the tap stops before the new one is launched and starts again if it does not run.
    init(
        checks: Bool,
        offerChanged: @escaping @MainActor () -> Void,
        stopTap: @escaping @MainActor () -> Void,
        startTap: @escaping @MainActor () -> Void
    ) {
        let version = Self.fact(ShellConstants.versionInfoKey)
        guard let current = AppVersion(version) else { Self.launchFails("Info.plist's version \(version) is no version") }
        self.current = current
        feed = Self.address(ShellConstants.updateFeedInfoKey)
        releasesPage = Self.address(ShellConstants.releasesPageInfoKey)
        flow = UpdateFlow(current: current, checks: checks)
        self.offerChanged = offerChanged
        self.stopTap = stopTap
        self.startTap = startTap
    }

    var offer: UpdateOffer { flow.offer }

    /// Looks at once and then on a fixed interval for the whole run; the flow decides which look asks.
    func watch() {
        Task { @MainActor in
            while true {
                handle(.look(Date()))
                do {
                    try await Task.sleep(for: ShellConstants.updateLookInterval)
                } catch {
                    preconditionFailure("the watch for updates has no one to cancel it, yet it was cancelled: \(error)")
                }
            }
        }
    }

    func switched(on: Bool) {
        Self.log.notice("checks for updates: \(on ? "on" : "off", privacy: .public)")
        handle(.switched(on: on, at: Date()))
    }

    /// «Проверить обновления сейчас»: the answer is the menu's first line.
    func checkNow() {
        handle(.asked(Date()))
    }

    /// The menu closed.
    func answerSeen() {
        handle(.seen)
    }

    /// «Новая версия! Обновить?»
    func installOffered() {
        handle(.chosen)
    }

    /// «Не удалось обновить. Открыть страницу»
    func openReleasesPage() {
        if !NSWorkspace.shared.open(releasesPage) {
            Self.log.error("no app opened the releases page")
            NSSound.beep()
        }
    }

    private func handle(_ event: UpdateFlow.Event) {
        let before = flow.offer
        let effect = flow.handle(event)
        if flow.offer != before { offerChanged() }
        switch effect {
        case .check:
            Task { await check() }
        case .install(let release):
            Task { await install(release) }
        case nil:
            break
        }
    }

    private func check() async {
        do {
            let release = try await ReleaseFeed.latest(from: feed)
            Self.log.notice("the latest version is \(release.version, privacy: .public), this one is \(self.current, privacy: .public)")
            handle(.checked(release))
        } catch {
            Self.log.error("no answer about a new version: \(String(describing: error), privacy: .public)")
            handle(.checkFailed)
        }
    }

    private func install(_ release: Release) async {
        Self.log.notice("installing \(release.version, privacy: .public) over \(self.current, privacy: .public)")
        let swap: UpdateSwap
        do {
            swap = try await Self.swap(in: release, over: current)
        } catch {
            Self.log.error("\(release.version, privacy: .public) was not installed: \(String(describing: error), privacy: .public)")
            handle(.installFailed)
            return
        }
        Self.log.notice("\(release.version, privacy: .public) is in place; launching it")
        stopTap()
        if await newVersionRuns() {
            finish(swap)
        } else {
            takeBack(swap)
        }
    }

    /// Off the main actor: reading the own signature touches the disk.
    private nonisolated static func swap(in release: Release, over current: AppVersion) async throws -> UpdateSwap {
        try await UpdateInstaller(target: Bundle.main.bundleURL, requirement: OwnSignature.requirement(), current: current)
            .install(release)
    }

    /// The new version was launched and still runs `updateSettleTime` later.
    private func newVersionRuns() async -> Bool {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        // The owner may be typing: the app in front stays there.
        configuration.activates = false
        do {
            let launched = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
            try await Task.sleep(for: ShellConstants.updateSettleTime)
            // An app that had already exited when it was looked up carries no process, -1.
            let runs = !launched.isTerminated && launched.processIdentifier > 0
            if !runs { Self.log.error("the new version exited right after its launch") }
            return runs
        } catch {
            Self.log.error("the new version was not launched: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// An old version that cannot be deleted does not keep this one running: the next update removes it.
    private func finish(_ swap: UpdateSwap) {
        do {
            try swap.discardOld()
        } catch {
            Self.log.error("the old version was not deleted: \(String(describing: error), privacy: .public)")
        }
        Self.log.notice("the new version runs; this one quits")
        NSApp.terminate(nil)
    }

    private func takeBack(_ swap: UpdateSwap) {
        do {
            try swap.restoreOld()
            Self.log.notice("the old version is back in its place")
        } catch {
            Self.log.fault("the old version was not put back: \(String(describing: error), privacy: .public)")
        }
        startTap()
        handle(.installFailed)
    }

    /// The launch stops: the bundle was built without its facts. The reason goes to the log first.
    private static func launchFails(_ reason: String) -> Never {
        log.fault("\(reason, privacy: .public)")
        fatalError(reason)
    }

    /// Bundle facts live in Bundle/Info.plist only (D8).
    private static func fact(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            launchFails("Info.plist has no \(key)")
        }
        return value
    }

    /// `URL` alone would take almost any text; an address names its scheme.
    private static func address(_ key: String) -> URL {
        let text = fact(key)
        guard let url = URL(string: text), url.scheme != nil else { launchFails("Info.plist's \(key) is no address: \(text)") }
        return url
    }
}
