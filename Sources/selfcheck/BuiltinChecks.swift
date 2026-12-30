// `manageBuiltin` on the desk from `desk()`, with BetterDisplay leaving the built-in display alone.
import Foundation

extension FakeSystem {
    var builtinActions: [String] { actions.filter { $0.hasSuffix(" 1") } }

    func unplug(_ ports: String...) {
        for port in ports { monitors[port]?.connected = false; monitors[port]?.online = false }
        failEnables = 1000  // nothing is there to turn on
    }

    /// macOS turns on what is plugged in.
    func plugIn(_ ports: String...) {
        for port in ports { monitors[port]?.connected = true; monitors[port]?.online = true }
        failEnables = 0
    }

    /// Display sleep, as recorded: the displays are listed as awake but under other IDs, so the monitors' own look off,
    /// and the monitors stop answering until a while after the wake.
    func displaysSleep(_ watcher: Watcher) {
        let online = monitors.filter(\.value.online).map(\.key)
        powered = false
        failEnables = 1000
        for port in online { monitors[port]?.online = false; monitors[port]?.silent = true }
        run(watcher, self, seconds: 600)
        powered = true
        failEnables = 0
        for port in online { monitors[port]?.online = true }
        run(watcher, self, seconds: 12)
        for port in online { monitors[port]?.silent = false }
    }

    /// The Mac's sleep and full wake, after which the monitors drop out once.
    func sleepAndWake(_ watcher: Watcher) {
        watcher.pause("will sleep")
        graphics = false
        run(watcher, self, seconds: 300)
        graphics = true
        run(watcher, self, seconds: 12)
        let connected = monitors.filter(\.value.connected).map(\.key)
        for port in connected { monitors[port]?.connected = false }
        run(watcher, self, seconds: 3)
        for port in connected { monitors[port]?.connected = true }
    }
}

/// Settled: both monitors show the Mac and the built-in display was turned off.
func managedDesk(allowNoDisplays: Bool = true) -> (Watcher, FakeSystem) {
    let (w, fake) = desk(allowNoDisplays: allowNoDisplays)
    fake.betterDisplay = false
    fake.standIn = true
    fake.builtinActive = true
    w.config.manageBuiltin = true
    run(w, fake, seconds: 60)
    check(fake.actions == ["off 1"], "builtin: off at the desk (\(fake.actions))")
    fake.actions = []
    return (w, fake)
}

func builtinChecks() {
    do {  // both on the other computer, then unplugged with a projector left; the first tries to turn it on fail
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        run(w, fake, seconds: 600)
        check(fake.builtinActions.isEmpty && fake.realActive == 0, "builtin: stays off while both are away (\(fake.actions))")
        fake.monitors["dispext2"] = FakeSystem.Monitor(identity: FakeSystem.msi, displayID: 9)
        fake.unplug("dispext0", "dispext1")
        fake.failBuiltin = 3
        run(w, fake, seconds: 5)
        check(fake.builtinActions.isEmpty, "builtin: not turned on straight away")
        run(w, fake, seconds: 40)
        check(fake.builtinActions == ["on 1", "on 1", "on 1", "on 1"], "builtin: on with none left (\(fake.builtinActions))")
        fake.plugIn("dispext1")
        fake.failBuiltin = 1000
        run(w, fake, seconds: 120)
        let tries = fake.builtinActions.filter { $0 == "off 1" }.count
        check((4...8).contains(tries), "builtin: turning it off once one is back backs off (\(tries) tries in 2 minutes)")
    }
    for away in [false, true] {  // both drop out for a moment, and their power mode can't be read for a while after
        let (w, fake) = managedDesk()
        if away { bothAway(w, fake) }
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 6)
        fake.plugIn("dispext0", "dispext1")
        for port in ["dispext0", "dispext1"] { fake.monitors[port]?.powerReads = [nil, nil, nil, nil, nil] }
        run(w, fake, seconds: 60)
        check(fake.builtinActions.isEmpty, "builtin: a dropout changes nothing, away \(away) (\(fake.builtinActions))")
    }
    // One or both back on the Mac, but macOS won't turn their displays on, or claims that it did
    for (claims, back) in [(false, ["dispext0"]), (true, ["dispext0"]), (false, ["dispext0", "dispext1"]), (true, ["dispext0", "dispext1"])] {
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        if claims { fake.ignoresEnables = true } else { fake.failEnables = 1000 }
        func show(_ readable: Bool) { for port in back { fake.setInput(port, !readable ? nil : port == "dispext0" ? 17 : 18) } }
        show(true)
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1"], "builtin: on while \(back) can't be turned on, claims \(claims) (\(fake.builtinActions))")
        fake.actions = []
        for second in 0..<600 { show(second % 7 > 0); run(w, fake, seconds: 1) }  // some reads fail
        show(true)
        check(fake.actions.count <= 24, "builtin: and the tries for \(back) are spaced out, claims \(claims) (\(fake.actions.count) in 10 minutes)")
        fake.ignoresEnables = false
        fake.failEnables = 0
        run(w, fake, seconds: 90)
        check(back.allSatisfy(fake.online) && !fake.builtinActive, "builtin: all as usual once \(back) can be turned on, claims \(claims)")
    }
    do {  // one slow try that fails isn't enough
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        run(w, fake, seconds: 30)
        fake.changeTakes = 12
        fake.failEnables = 1
        fake.setInput("dispext0", 17)
        run(w, fake, seconds: 60)
        check(fake.actions.suffix(2) == ["on 3", "on 3"], "builtin: stays off if the second try works (\(fake.actions))")
    }
    do {  // plugged in again without macOS listing their displays, whose IDs aren't known
        let (w, fake) = managedDesk()
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        for port in ["dispext0", "dispext1"] { fake.monitors[port]?.connected = true }
        run(w, fake, seconds: 300)
        check(fake.builtinActions == ["on 1"], "builtin: stays on for displays that aren't there (\(fake.builtinActions))")
    }
    do {  // one switched off, then both, then one on
        let (w, fake) = managedDesk()
        fake.setInput("dispext0", 15)
        fake.switchOff("dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions.isEmpty, "builtin: off with one away and one switched off (\(fake.actions))")
        fake.switchOff("dispext0", reads: [5, nil, 5, nil, 5])
        run(w, fake, seconds: 600)
        check(fake.builtinActions == ["on 1"], "builtin: on once both are switched off (\(fake.actions))")
        fake.switchOn("dispext1", w)
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1", "off 1"], "builtin: off again once one is on (\(fake.builtinActions))")
        fake.switchOff("dispext1")
        run(w, fake, seconds: 15)
        fake.switchOn("dispext1", w)
        run(w, fake, seconds: 8)
        fake.switchOff("dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1", "off 1", "on 1"], "builtin: stays on if one is on for 8s only (\(fake.builtinActions))")
    }
    do {  // off without ever saying so
        let (w, fake) = managedDesk()
        for port in ["dispext0", "dispext1"] { fake.monitors[port]?.silent = true }
        run(w, fake, seconds: 25)
        check(fake.builtinActions.isEmpty, "builtin: failed reads don't turn it on")
        run(w, fake, seconds: 30)
        check(fake.builtinActions == ["on 1"], "builtin: on after long silence (\(fake.builtinActions))")
    }
    for (power, timeout) in [(4, 30), (nil, 0)] as [(Int?, Double)] {  // off with only their inputs still reading
        let (w, fake) = managedDesk()
        w.config.ddcLossTimeout = timeout
        bothAway(w, fake)
        run(w, fake, seconds: 60)
        for port in ["dispext0", "dispext1"] { fake.monitors[port]?.power = power }
        run(w, fake, seconds: 25)
        check(fake.builtinActions.isEmpty, "builtin: a power mode of \(power as Any) for a moment changes nothing")
        run(w, fake, seconds: 600)
        check(fake.builtinActions == ["on 1"], "builtin: on once the power mode reads \(power as Any), timeout \(timeout) (\(fake.builtinActions))")
    }
    let erratic: [(String, (FakeSystem, String, Int) -> Int?)] = [
        ("on while their displays are off", { fake, port, _ in fake.online(port) ? 5 : 1 }),
        ("on but no input while their displays are off", { fake, port, _ in
            fake.setInput(port, !fake.online(port) ? nil : port == "dispext0" ? 17 : 18)
            return fake.online(port) ? 5 : 1
        }),
        ("off and on in turn", { _, _, count in count % 2 == 0 ? 5 : 1 }),
    ]
    for (name, reading) in erratic {  // both switched off, but their power mode doesn't settle
        for takes in [0, 14] as [TimeInterval] {
            let (w, fake) = managedDesk()
            var counts: [String: Int] = [:]
            fake.changeTakes = takes
            fake.powerReading = { port in counts[port, default: 0] += 1; return reading(fake, port, counts[port]!) }
            run(w, fake, seconds: 90)
            check(fake.builtinActive, "builtin: on with both reading \(name), changes take \(takes)s (\(fake.builtinActions))")
            run(w, fake, seconds: 1800)
            check(fake.builtinActions == ["on 1"], "builtin: and it stays on, reading \(name), changes take \(takes)s (\(fake.builtinActions))")
        }
    }
    do {  // both off without saying so, and their links drop out again and again
        let (w, fake) = managedDesk()
        for port in ["dispext0", "dispext1"] { fake.monitors[port]?.power = nil }
        for _ in 0..<60 {
            fake.unplug("dispext0", "dispext1")
            run(w, fake, seconds: 2)
            fake.plugIn("dispext0", "dispext1")
            run(w, fake, seconds: 20)
            if fake.now.timeIntervalSince1970 > 1_000_130 { check(fake.builtinActive, "builtin: on while the links keep dropping out") }
        }
        check(fake.builtinActions == ["on 1"], "builtin: and it stays on (\(fake.builtinActions))")
    }
    do {  // the last one is switched on again within a minute, before its input reads: not another app's doing
        let (w, fake) = managedDesk()
        ["dispext0", "dispext1"].forEach { fake.switchOff($0) }
        run(w, fake, seconds: 8)
        fake.monitors["dispext1"]?.power = 1
        fake.monitors["dispext1"]?.input = nil
        fake.monitors["dispext1"]?.online = true
        run(w, fake, seconds: 3)
        check(!w.noneLeftUndone, "builtin: a monitor switched on again leaves allowNoDisplays alone")
    }
    do {  // the lid is closed with both switched off: macOS needs a display, and the last one stays on
        let (w, fake) = managedDesk()
        ["dispext0", "dispext1"].forEach { fake.switchOff($0) }
        run(w, fake, seconds: 60)
        fake.actions = []
        fake.lid = true
        fake.builtinActive = false
        fake.standIn = false
        nothingOn(fake)
        run(w, fake, seconds: 4)
        somethingOn(fake)
        run(w, fake, seconds: 60)
        check(fake.actions == ["on 3"], "builtin: one switched-off monitor's display on with the lid closed (\(fake.actions))")
    }
    do {  // powerd never says the displays are awake again: left alone while they sleep, on once someone uses the Mac
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        run(w, fake, seconds: 60)
        fake.powered = false
        fake.local = .asleep
        fake.fresh = .asleep
        fake.unplug("dispext0", "dispext1")
        for second in 0..<4 * 3600 {  // put to sleep by hand, so it was used just before
            fake.idle = TimeInterval(second)
            run(w, fake, seconds: 1)
        }
        check(fake.builtinActions.isEmpty, "builtin: left alone for hours of display sleep (\(fake.builtinActions))")
        fake.idle = 1
        run(w, fake, seconds: 30)
        check(fake.builtinActive, "builtin: on once someone uses the Mac, whatever powerd says")
    }
    do {  // turned on often, with a monitor in use in between: one refusal is still retried quickly
        let (w, fake) = managedDesk()
        for _ in 0..<6 {
            fake.unplug("dispext0", "dispext1")
            run(w, fake, seconds: 30)
            fake.plugIn("dispext0", "dispext1")
            run(w, fake, seconds: 45)
        }
        fake.failBuiltin = 1
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 15)
        check(fake.builtinActive, "builtin: a refusal after \(fake.builtinActions.count) changes is retried quickly")
    }
    do {  // a monitor that never reports its power mode doesn't count; nor can it be read whether the displays sleep
        let (w, fake) = simulation()
        fake.builtinActive = false
        fake.powered = nil
        fake.display.power = nil
        w.config.manageBuiltin = true
        run(w, fake, seconds: 60)
        check(fake.actions == ["on 1"], "builtin: on with a monitor without a power mode (\(fake.actions))")
    }
    do {  // BetterDisplay turns it off whenever a monitor's display is on: the last one, switched off, goes off too
        let (w, fake) = managedDesk()
        fake.betterDisplay = true
        ["dispext0", "dispext1"].forEach { fake.switchOff($0) }
        run(w, fake, seconds: 60)
        check(fake.actions == ["off 3", "on 1", "bd: built-in off", "off 2", "on 1"], "builtin: on with BetterDisplay's rule (\(fake.actions))")
    }
    for undoneAfter in [1, 20] {  // turned off again each time: no loop, but never given up either
        let (w, fake) = managedDesk()
        fake.unplug("dispext0", "dispext1")
        var on = 0
        for _ in 0..<3600 {
            run(w, fake, seconds: 1)
            on = fake.builtinActive ? on + 1 : 0
            if on >= undoneAfter { fake.builtinActive = false }
        }
        let tries = fake.builtinActions.count
        check((50...70).contains(tries), "builtin: undone after \(undoneAfter)s: tried about once a minute (\(tries) in an hour)")
        run(w, fake, seconds: 180)
        check(fake.builtinActive, "builtin: undone after \(undoneAfter)s: on once that stops")
        fake.builtinActive = false
        fake.falseSuccess = 1
        run(w, fake, seconds: 5)
        check(fake.builtinActive, "builtin: turned off after it stayed on: tried quickly again")
    }
    do {  // slow changes: not another one meanwhile, and a slow monitor isn't one that can't be turned on
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        run(w, fake, seconds: 30)
        fake.changeTakes = 12
        fake.setInput("dispext0", 17)
        fake.setInput("dispext1", 18)
        run(w, fake, seconds: 60)
        check(fake.builtinActions.isEmpty, "builtin: stays off while both are slow to come back (\(fake.builtinActions))")
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 15)
        fake.plugIn("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1", "off 1"] && !fake.builtinActive,
              "builtin: slow changes don't overlap, and it goes off if replugged meanwhile (\(fake.builtinActions))")
    }
    for paused in [false, true] {  // with nothing on, macOS's stand-in display reads asleep, also when woken unplugged
        let (w, fake) = managedDesk()
        fake.local = .asleep
        fake.fresh = .asleep
        fake.powered = !paused
        run(w, fake, seconds: 10)
        check(w.sleeping == paused, "builtin: paused only while the displays sleep (\(paused))")
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        fake.powered = true
        run(w, fake, seconds: 30)
        check(fake.builtinActive, "builtin: on while the stand-in display reads asleep, paused before \(paused)")
    }
    do {  // the displays go to sleep, giving it another ID, while it is being turned off
        let (w, fake) = managedDesk()
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        fake.plugIn("dispext0", "dispext1")
        fake.changeTakes = 15
        run(w, fake, seconds: 38)
        fake.powered = false
        run(w, fake, seconds: 60)
        fake.powered = true
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1", "off 1", "on 1"] && fake.builtinActive, "builtin: turned on by the ID it has while awake (\(fake.actions))")
    }
    do {  // turning it off would leave nothing on
        let (w, fake) = desk(allowNoDisplays: false)
        fake.betterDisplay = false
        fake.builtinActive = true
        bothAway(w, fake)
        w.config.manageBuiltin = true
        run(w, fake, seconds: 60)
        check(fake.builtinActions.isEmpty, "builtin: the last display stays on without allowNoDisplays (\(fake.actions))")
    }
    do {  // turned off in the config
        let (w, fake) = managedDesk()
        w.config.manageBuiltin = false
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1"], "builtin: on once the option is off (\(fake.builtinActions))")
    }
    // Sleep and wake
    let states: [(String, (Watcher, FakeSystem) -> Void)] = [
        ("both on the Mac", { _, _ in }),
        ("one away", { _, fake in fake.setInput("dispext0", 15) }),
        ("both switched off", { _, fake in ["dispext0", "dispext1"].forEach { fake.switchOff($0) } }),
        ("both unplugged", { _, fake in fake.unplug("dispext0", "dispext1") }),
        ("turned on by hand", { w, fake in fake.builtinActive = true }),
    ]
    for (name, set) in states {
        let (w, fake) = managedDesk()
        set(w, fake)
        run(w, fake, seconds: 60)
        let before = fake.builtinActions
        fake.displaysSleep(w)
        run(w, fake, seconds: 60)
        check(fake.builtinActions == before, "builtin: \(name): the same after a display sleep (\(fake.builtinActions))")
        fake.sleepAndWake(w)
        run(w, fake, seconds: 60)
        check(fake.builtinActions == before, "builtin: \(name): the same after a wake (\(fake.builtinActions))")
    }
    for systemSleep in [false, true] {  // macOS turns it on by itself at a wake
        let (w, fake) = managedDesk()
        if systemSleep { w.pause("will sleep"); fake.graphics = false } else { fake.powered = false }
        run(w, fake, seconds: 300)
        fake.graphics = true
        fake.powered = true
        run(w, fake, seconds: 12)
        fake.builtinActive = true
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["off 1"], "builtin: on after a wake is turned off, system sleep \(systemSleep) (\(fake.builtinActions))")
    }
    do {  // unplugged with the lid closed
        let (w, fake) = managedDesk()
        fake.lid = true
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 120)
        check(fake.builtinActions.isEmpty, "builtin: left alone with the lid closed (\(fake.builtinActions))")
        fake.lid = false
        run(w, fake, seconds: 15)
        check(fake.builtinActions == ["on 1"], "builtin: on after opening the lid (\(fake.builtinActions))")
    }
    for recorded in [true, false] {  // restarted after a crash, or found off as BetterDisplay left it
        let (w, fake) = managedDesk()
        if !recorded { fake.state = RuntimeState() }
        let restarted = Watcher(system: fake, config: w.config)
        run(restarted, fake, seconds: 60)
        check(fake.builtinActions.isEmpty && !fake.state.isEmpty, "builtin: restarted with it off, recorded \(recorded) (\(fake.builtinActions))")
        restarted.system.restoreAll()
        check(fake.builtinActive, "builtin: then on when stopped, recorded \(recorded)")
    }
    do {  // turned on while the watcher wasn't running
        let (w, fake) = managedDesk()
        fake.builtinActive = true
        run(Watcher(system: fake, config: w.config), fake, seconds: 60)
        check(fake.builtinActions == ["off 1"], "builtin: a restart applies the rule (\(fake.builtinActions))")
    }
    do {  // stopping
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        fake.actions = []
        var stopped = false
        w.stopped = { stopped = true }
        w.handleSignals()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        kill(getpid(), SIGTERM)
        for _ in 0..<50 where !stopped { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
        w.signalSources.forEach { $0.cancel() }
        [SIGTERM, SIGINT, SIGHUP].forEach { signal($0, SIG_DFL) }
        check(stopped && fake.actions == ["on 1", "on 3", "on 2"], "builtin: on first when stopping (\(fake.actions))")
    }
    let displays = [DisplayInfo(id: 3, builtin: false, active: true, vendor: 4268, model: 16858, serial: 1),
                    DisplayInfo(id: 1, builtin: true, active: true, vendor: 0, model: 0, serial: 0)]
    check(Displays.builtin(in: displays) == 1 && Displays.builtin(in: [displays[0]]) == nil, "builtin: found among the displays")
    // Turned on by hand
    let ends: [(String, (Watcher, FakeSystem) -> Void)] = [
        ("replugged", { w, fake in
            fake.unplug("dispext1")
            run(w, fake, seconds: 30)
            check(fake.builtinActions.isEmpty, "override: kept with one unplugged (\(fake.builtinActions))")
            fake.plugIn("dispext1")
        }),
        ("switched on", { w, fake in fake.switchOff("dispext1"); run(w, fake, seconds: 30); fake.switchOn("dispext1", w) }),
    ]
    for (name, end) in ends {
        let (w, fake) = managedDesk()
        fake.builtinActive = true
        run(w, fake, seconds: 60)
        bothAway(w, fake)
        run(w, fake, seconds: 30)
        fake.setInput("dispext1", 18)
        fake.lid = true
        run(w, fake, seconds: 60)
        fake.lid = false
        fake.builtinActive = false  // not listed until a moment after the lid opens
        run(w, fake, seconds: 2)
        fake.builtinActive = true
        run(w, fake, seconds: 60)
        fake.unplug("dispext1")
        run(w, fake, seconds: 3)
        fake.plugIn("dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions.isEmpty, "override: kept through inputs, the lid and a dropout (\(fake.builtinActions))")
        end(w, fake)
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["off 1"], "override: over once a monitor is \(name) (\(fake.builtinActions))")
    }
    do {  // something turns it on each time, as soon as it is turned off
        let (w, fake) = managedDesk()
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 60)
        fake.plugIn("dispext0", "dispext1")
        for _ in 0..<600 { fake.builtinActive = true; run(w, fake, seconds: 1) }
        check(fake.builtinActions == ["on 1", "off 1"], "override: no fight over turning it off (\(fake.builtinActions))")
    }
}
