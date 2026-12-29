import Foundation

/// What the menu says about a new version (D17).
public enum UpdateOffer: Equatable, Sendable {
    case none
    case available(AppVersion)
    case installing
    case failed
    /// The owner asked: on its way, then no news, naming the version that runs, or no answer.
    case checking
    case upToDate(AppVersion)
    case checkFailed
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
        /// The owner asked now, whatever the switch and the last question.
        case asked(Date)
        /// The menu closed: the answer to the owner's own question was read.
        case seen
        /// The owner's switch of the daily question.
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

    /// The owner's own question: unlike the daily one, it is always answered in the menu.
    private enum OwnersQuestion {
        case none
        case open
        case noNews
        case noAnswer
    }

    /// D17: once a day.
    private static let checkInterval: TimeInterval = 24 * 60 * 60

    private let current: AppVersion
    private var checks: Bool
    private var state = State.nothing
    private var owners = OwnersQuestion.none
    /// A question is open: no second one until its answer.
    private var asking = false
    /// When the last question was asked; nil when the next look has to ask: at launch, after a failure, at the switch.
    private var asked: Date?

    public init(current: AppVersion, checks: Bool) {
        self.current = current
        self.checks = checks
    }

    public var offer: UpdateOffer {
        if case .installing = state { return .installing }
        switch owners {
        case .none: break
        case .open: return .checking
        case .noNews: return .upToDate(current)
        case .noAnswer: return .checkFailed
        }
        switch state {
        case .nothing: return .none
        case .offered(let release): return .available(release.version)
        case .installing: return .installing
        case .failed: return .failed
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
            owners = owners == .open && release.version <= current ? .noNews : .none
        case .checkFailed:
            guard asking else { return nil }
            asking = false
            asked = nil
            if owners == .open { owners = .noAnswer }
        case .chosen:
            guard case .offered(let release) = state else { return nil }
            state = .installing
            owners = .none
            return .install(release)
        case .installFailed:
            guard case .installing = state else { return nil }
            state = .failed
        case .asked(let now):
            if case .installing = state { return nil }
            owners = .open
            return asking ? nil : ask(at: now)
        case .seen:
            if owners != .open { owners = .none }
        case .switched(let on, let now):
            checks = on
            asked = nil
            guard !on else { return look(at: now) }
            asking = false
            owners = .none
            if case .installing = state { return nil }
            state = .nothing
        }
        return nil
    }

    private mutating func look(at now: Date) -> Effect? {
        guard checks, !asking, isDue(at: now) else { return nil }
        if case .installing = state { return nil }
        return ask(at: now)
    }

    private mutating func ask(at now: Date) -> Effect {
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
