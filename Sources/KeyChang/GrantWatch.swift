/// The Accessibility grant, looked at for the whole run: the tap starts when AX trust comes and
/// stops when the grant goes. The tap needs AX trust and the right to post events, both given by
/// the one Accessibility grant (architecture F10). AX trust alone decides a start, and creating the
/// tap is the judge: the right to post (`CGPreflightPostEventAccess`) is reported (Apple Developer
/// Forums threads 727984, 735204) not to update while a process runs, so it never decides a
/// start. It counts only as a loss: there at the look that started the running tap, gone now; an
/// app removed from the Accessibility list, not unticked, is reported to keep AX trust (735204).
/// A tap left running after its grant was revoked is reported (844416, 735204) to hang the
/// system's keyboard and mouse; not reproduced here, the grant is never revoked on purpose. This
/// process only asks the preflights; it never calls `CGRequestPostEventAccess` or
/// `CGRequestListenEventAccess`.
struct GrantWatch {
    /// What one look at the grant does to the tap.
    enum Step: Equatable {
        case nothing
        case start
        case stop
    }

    /// AX trust at the last look; false before the first, after a stop and after `lost()`.
    private(set) var granted = false

    /// The right to post events at the look that started the running tap; a tap this watch did not
    /// start is not stopped for it.
    private var couldPostAtStart = false

    /// One look, remembered for the next. A running tap stops when AX trust is gone, or when the
    /// right to post was there at its start and is gone now. Without a running tap, AX trust that
    /// came starts one once for that transition, not on every look: starting reads the login
    /// shell's PATH and builds the model.
    mutating func look(trusted: Bool, canPost: Bool, tapRunning: Bool) -> Step {
        if tapRunning {
            guard trusted, canPost || !couldPostAtStart else {
                granted = false
                return .stop
            }
            granted = true
            return .nothing
        }
        defer { granted = trusted }
        guard trusted, !granted else { return .nothing }
        couldPostAtStart = canPost
        return .start
    }

    /// The tap stopped itself as the grant went (`TapController.grantLost`): the next look that
    /// finds AX trust starts a tap again.
    mutating func lost() {
        granted = false
    }
}
