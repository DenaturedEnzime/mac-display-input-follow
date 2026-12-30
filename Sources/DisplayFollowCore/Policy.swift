import Foundation

/// What the watcher should do after one reading. Pure, so it can be checked offline.
public enum Decision: Equatable {
    case none
    case away(input: Int?)  // monitor shows another input, or is switched off (nil): move windows off it
    case back(input: Int)   // monitor shows the Mac again: bring it back
}

public enum Policy {
    /// - Parameters:
    ///   - input: the monitor's current input, or nil if DDC did not answer.
    ///   - macInput: the input the Mac is connected to.
    ///   - isAway: whether the watcher has already turned this monitor off.
    ///   - activeDisplays: number of active displays right now.
    ///   - needsOtherDisplay: whether going away removes this display (disable/mirror) rather than only running hooks.
    ///   - allowNoDisplays: whether this display may be turned off even if it is the last one on (`allowNoDisplays`).
    public static func decide(input: Int?, macInput: Int, isAway: Bool, activeDisplays: Int,
                              needsOtherDisplay: Bool = true, allowNoDisplays: Bool = false) -> Decision {
        guard let input else { return .none }
        if input != macInput {
            // Never turn off or mirror away the last active display (e.g. laptop lid closed), unless asked to.
            let allowed = !needsOtherDisplay || activeDisplays > 1 || allowNoDisplays
            return !isAway && allowed ? .away(input: input) : .none
        }
        return isAway ? .back(input: input) : .none
    }
}

extension Policy {
    /// A monitor the watcher turned off is turned back on if DDC has been silent this long:
    /// it may have been powered off, or the Mac can no longer tell what it shows.
    public static func ddcLost(lastReply: Date, now: Date, timeout: TimeInterval) -> Bool {
        timeout > 0 && now.timeIntervalSince(lastReply) > timeout
    }

    /// Right after a display is turned back on, or the Mac wakes, the Mac's signal takes a few seconds to
    /// appear, and a monitor with auto input-select can jump to another input meanwhile. Readings of another
    /// input are ignored until a port's settle time is over, so the display isn't turned straight back off.
    public static let settleAfterTurningOn: TimeInterval = 15
    /// After a wake, counted from the end of `wakeGrace`.
    public static let settleAfterWake: TimeInterval = 20

    public static func settling(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return now < until
    }

    /// How long the monitors in use have to stay the same before the built-in display is changed, unless all are switched
    /// off. A monitor that drops out for a moment can look gone until the next `RealSystem.discoveryInterval`.
    public static let builtinDelay: TimeInterval = 8
    /// How long one has to be in use without a break before the built-in display is turned off for it.
    public static let builtinOffDelay: TimeInterval = 10
    /// Without one in use for that long, the built-in display is turned on after this, whatever the monitors report.
    public static let builtinUndecided: TimeInterval = 60
    /// How long the built-in display has to stay on for turning it on to count as having worked.
    public static let builtinStaysOn: TimeInterval = 60

    /// Seconds to wait before retrying to turn a display on after `attempts` failures: quick at first,
    /// then once a minute, for as long as it takes.
    public static func restoreBackoff(attempts: Int) -> TimeInterval {
        let steps: [TimeInterval] = [2, 5, 10, 15, 30]
        return attempts <= 0 ? 0 : attempts <= steps.count ? steps[attempts - 1] : 60
    }

    public static func settling(turnedOnAt: Date?, now: Date, window: TimeInterval = settleAfterTurningOn) -> Bool {
        guard let turnedOnAt else { return false }
        return now.timeIntervalSince(turnedOnAt) < window
    }
}

/// A monitor's power mode (VCP 0xD6). One switched off with its own button can stay connected and keep reporting the
/// Mac's input, so nothing else tells.
///
/// Failed reads, common while a monitor is off, and other values say nothing: one that is on can report 4 for a moment.
public struct MonitorPower: Equatable {
    public static let on = 1
    public static let off = 5

    /// nil until known, and for a monitor that doesn't report it.
    public private(set) var mode: Int?
    var lastRead: Int?
    var count = 0

    /// Changes `mode` once `required` reads agree.
    public mutating func read(_ value: Int?, required: Int) {
        guard value == Self.on || value == Self.off else { return }
        count = value == lastRead ? count + 1 : 1
        lastRead = value
        if count >= required { mode = value }
    }
}

/// Acts on a decision only after it has come out the same for `required` reads in a row,
/// so one bad or transitional DDC reading cannot turn a monitor off.
public struct Confirmer: Equatable {
    var pending: Decision = .none
    var count = 0

    public init() {}

    public mutating func confirm(_ decision: Decision, required: Int) -> Decision {
        guard decision != .none else { self = Confirmer(); return .none }
        if decision == pending { count += 1 } else { pending = decision; count = 1 }
        guard count >= max(required, 1) else { return .none }
        self = Confirmer()
        return decision
    }
}
