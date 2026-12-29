import Foundation

/// What the menu says about a new version (D17).
public enum UpdateOffer: Equatable, Sendable {
    case none
    case available(AppVersion)
    case installing
    case failed
}

/// When KeyChang asks for a new version and what comes of the answer (D17). Pure: the app reports what
/// happened and runs the effect it gets back.
public struct UpdateFlow: Sendable {
    public enum Event: Equatable, Sendable {
        /// The app looks whether it is time to ask.
        case look(Date)
        case checked(Release)
        case checkFailed
        /// The owner chose the offered version.
        case chosen
        case installFailed
        /// The owner's switch «Проверять обновления».
        case switched(on: Bool, at: Date)
    }

    public enum Effect: Equatable, Sendable {
        case check
        case install(Release)
    }

    private enum State {
        case nothing
        case offered(Release)
        case installing
        case failed
    }

    /// D17: once a day.
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    private let current: AppVersion
    private var checks: Bool
    private var state = State.nothing
    /// A question is open: no second one until its answer.
    private var asking = false
    /// When the last question was asked; nil when the next look has to ask: at launch, after a failure, at the switch.
    private var asked: Date?

    public init(current: AppVersion, checks: Bool) {
        self.current = current
        self.checks = checks
    }

    public var offer: UpdateOffer {
        switch state {
        case .nothing: .none
        case .offered(let release): .available(release.version)
        case .installing: .installing
        case .failed: .failed
        }
    }

    public mutating func handle(_ event: Event) -> Effect? {
        switch event {
        case .look(let now):
            return look(at: now)
        case .checked(let release):
            // Switched off meanwhile, no question is open, and the answer is dropped.
            guard asking else { return nil }
            asking = false
            if case .installing = state { return nil }
            state = release.version > current ? .offered(release) : .nothing
        case .checkFailed:
            guard asking else { return nil }
            asking = false
            asked = nil
        case .chosen:
            guard case .offered(let release) = state else { return nil }
            state = .installing
            return .install(release)
        case .installFailed:
            guard case .installing = state else { return nil }
            state = .failed
        case .switched(let on, let now):
            checks = on
            asked = nil
            guard !on else { return look(at: now) }
            asking = false
            if case .installing = state { return nil }
            state = .nothing
        }
        return nil
    }

    private mutating func look(at now: Date) -> Effect? {
        guard checks, !asking, isDue(at: now) else { return nil }
        if case .installing = state { return nil }
        asking = true
        asked = now
        return .check
    }

    /// A question from the future was asked before the clock was set back: it silences nothing.
    private func isDue(at now: Date) -> Bool {
        guard let asked else { return true }
        return now < asked || now >= asked + Self.checkInterval
    }
}
