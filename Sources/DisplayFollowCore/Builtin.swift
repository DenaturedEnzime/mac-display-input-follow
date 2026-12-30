import CoreGraphics
import Foundation

/// What `followBuiltin` goes by. The display itself is followed in `ports`, as `builtinPort`.
struct BuiltinState {
    /// Ports of the monitors in use, each with since when without a break, and when that last changed.
    var inUse: [String: Date]?
    var changedAt = Date.distantPast
    /// The monitors that are plugged in, and when that last changed.
    var connected: Set<String> = []
    var connectedAt = Date.distantPast
    /// When one of them had last been in use for `builtinOffDelay`.
    var steadyAt = Date.distantPast
    /// The monitors in use when the display was last set, or left on; nil to set it again.
    var setFor: Set<String>?
    /// When the displays last woke or the lid was last closed.
    var restedAt = Date.distantPast
    var onSince: Date?
}

extension Watcher {
    /// Sorts before the monitors' ports, so it is turned on first when the watcher stops.
    static let builtinPort = "builtin"

    /// Keeps the built-in display off while a configured monitor is in use, showing the Mac or not, and on otherwise.
    /// If something else turns it on while one is in use, it is left on until another comes into use. If something else
    /// turns it off while none is, it is turned on again, however often: there may be no other screen.
    func followBuiltin(_ state: inout PortState, isOn: Bool, active: inout Int) {
        let now = system.now
        // Not the last one seen: IDs change while the displays sleep.
        if !isOn { state.displayID = Displays.builtinID }
        guard system.lidClosed() != true else { builtin.restedAt = now; return }

        // Not one whose power mode stopped reading, as it may be off, or whose display can't be turned on: better a
        // display too many than none. For the same reason `ddcLossTimeout` 0 doesn't mean never here.
        let timeout = config.ddcLossTimeout > 0 ? config.ddcLossTimeout : Config().ddcLossTimeout
        let connected = ports.filter { !$0.value.gone && $0.value.identity.flatMap(config.monitor) != nil }
        let monitors = connected.filter {
            $0.value.displayID != nil && ($0.value.restore?.attempts ?? 0) == 0
                && !($0.value.unseenSinceWake && ($0.value.isAway || now.timeIntervalSince(builtin.restedAt) > timeout))
                && !Policy.ddcLost(lastReply: max($0.value.lastPowerReply ?? now, builtin.restedAt), now: now, timeout: timeout)
        }
        // A single read of off counts here. So does its display still being off because of that, as the power mode of a
        // monitor that is off might read on then.
        var inUse = Set(monitors.filter {
            $0.value.power.mode == MonitorPower.on && $0.value.power.lastRead == MonitorPower.on
                && !($0.value.switchedOff && $0.value.isAway)
        }.keys)
        // One should be on but isn't, and no other is: then one showing another computer doesn't count either.
        if connected.values.contains(where: { $0.restore?.attempts ?? 0 > 1 }),
           !connected.values.contains(where: { !$0.isAway && $0.restore == nil }) { inUse = [] }
        let before = builtin.inUse
        let since = Dictionary(uniqueKeysWithValues: inUse.map { ($0, before?[$0] ?? now) })
        builtin.inUse = since
        if before.map({ Set($0.keys) }) != inUse || monitors.contains(where: { $0.value.power.mode == nil }) { builtin.changedAt = now }
        if Set(connected.keys) != builtin.connected { (builtin.connected, builtin.connectedAt) = (Set(connected.keys), now) }
        // Certain, so without `builtinDelay`, unless one was just unplugged: it might be back in a moment.
        let allOff = !connected.isEmpty && connected.values.allSatisfy { $0.power.mode == MonitorPower.off }
            && now.timeIntervalSince(builtin.connectedAt) >= Policy.builtinDelay
        // Counted between readings, as the clock also runs while the monitor is silent or a display change is under way.
        let steady = since.contains { port, start in
            guard let state = ports[port], let reply = state.lastPowerReply else { return false }
            return reply.timeIntervalSince(max(start, state.lastPowerOff ?? start)) > Policy.builtinOffDelay
        }
        if steady || before == nil { builtin.steadyAt = now }
        guard now.timeIntervalSince(builtin.restedAt) >= Policy.builtinDelay else { return }

        builtin.onSince = isOn ? builtin.onSince ?? now : nil
        if steady || builtin.onSince.map({ now.timeIntervalSince($0) >= Policy.builtinStaysOn }) ?? false { state.restore = nil }
        if isOn == state.isAway {
            state.away = isOn ? nil : .off
            builtin.setFor = nil
            // macOS turns displays on by itself at a wake.
            if isOn, !inUse.isEmpty, now.timeIntervalSince(builtin.restedAt) >= Policy.settleAfterWake {
                builtin.setFor = inUse
                log("built-in display turned on by something else; leaving it on until a monitor is plugged in or switched on")
            }
        }
        // Readings that keep changing mustn't leave the Mac without a screen.
        if now.timeIntervalSince(max(builtin.steadyAt, builtin.restedAt)) >= Policy.builtinUndecided { inUse = [] }
        else if !allOff, now.timeIntervalSince(builtin.changedAt) < Policy.builtinDelay { return }
        let leftOn = !inUse.isEmpty && builtin.setFor.map(inUse.isSubset) ?? false
        if leftOn || isOn == inUse.isEmpty {
            builtin.setFor = inUse
            return
        }
        // Until it is seen as it should be: the monitors can change again meanwhile.
        builtin.setFor = nil
        if inUse.isEmpty {
            restoreDisplay(&state, port: Self.builtinPort, reason: "no monitor is in use")
        } else if steady, active > 1 || allowsNoDisplays, now >= state.nextChange ?? .distantPast, let id = state.displayID {
            disableDisplay(&state, port: Self.builtinPort, id: id, active: &active, why: "display [builtin] a monitor is in use")
        }
    }
}
