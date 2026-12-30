// The Mac or only its displays asleep, on the desk from `managedDesk()`. As recorded there, sleeping displays are listed
// as asleep, or as awake under other IDs that belong to no port. The monitors keep answering, except for a while at the
// wake.
import Foundation

extension FakeSystem {
    enum Sleep: CaseIterable { case listedAsleep, otherIDs, system }

    func sleep(_ kind: Sleep, _ watcher: Watcher, meanwhile: () -> Void) {
        let online = monitors.filter(\.value.online).map(\.key)
        powered = false
        failEnables = 1000
        switch kind {
        case .listedAsleep: (local, fresh) = (.asleep, .asleep)
        case .otherIDs: for port in online { monitors[port]?.online = false }
        case .system: watcher.pause("will sleep"); graphics = false
        }
        run(watcher, self, seconds: 600)
        meanwhile()
        (powered, graphics, local, fresh, failEnables) = (true, true, .awake, .awake, 0)
        for port in online { monitors[port]?.online = true; monitors[port]?.silent = true }
        run(watcher, self, seconds: 20)
        for port in online { monitors[port]?.silent = false }
    }
}

func sleepChecks() {
    for away in [[], ["dispext0"], ["dispext0", "dispext1"]] {
        for kind in FakeSystem.Sleep.allCases {
            let (w, fake) = managedDesk()
            for port in away { fake.setInput(port, 15) }
            run(w, fake, seconds: 60)
            fake.actions = []
            fake.sleep(kind, w) {
                check(fake.actions.isEmpty, "sleep: away \(away), \(kind): nothing is tried meanwhile (\(fake.actions.count) tries)")
                fake.actions = []
            }
            run(w, fake, seconds: 120)
            check(fake.actions == (away.count == 2 ? ["on 1"] : []),
                  "sleep: away \(away), \(kind): the same after the wake, but never without a display (\(fake.actions))")
            guard away.count == 1 else { continue }
            fake.unplug("dispext1")
            run(w, fake, seconds: 60)
            check(fake.builtinActions == ["on 1"], "sleep: \(kind): one still away doesn't count on its own (\(fake.builtinActions))")
        }
    }
    do {  // after a wake, each only counts for the built-in display once it showed the Mac or was switched off
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        fake.sleep(.system, w) { fake.actions = [] }
        run(w, fake, seconds: 60)
        fake.setInput("dispext1", 18)
        run(w, fake, seconds: 60)
        fake.unplug("dispext1")
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1", "off 1", "on 1"], "sleep: the one still away doesn't count (\(fake.builtinActions))")
        fake.switchOff("dispext0")
        run(w, fake, seconds: 10)
        fake.switchOn("dispext0", w)
        run(w, fake, seconds: 60)
        check(!fake.builtinActive, "sleep: it does once it was switched off and on (\(fake.builtinActions))")
    }
    do {  // both switched to the other computer meanwhile
        let (w, fake) = managedDesk()
        fake.sleep(.system, w) { bothAway(w, fake); fake.actions = [] }
        run(w, fake, seconds: 60)
        check(fake.actions.last == "on 1", "sleep: on if both are away by the wake (\(fake.actions))")
    }
    do {  // their displays' IDs were swapped meanwhile, while they were off
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        fake.sleep(.system, w) {
            fake.monitors["dispext0"]?.displayID = 2
            fake.monitors["dispext1"]?.displayID = 3
        }
        run(w, fake, seconds: 60)
        fake.setInput("dispext0", 17)
        run(w, fake, seconds: 10)
        check(fake.online("dispext0"), "sleep: on under its new ID (\(fake.actions))")
    }
    do {  // the input of one never reads again, only its power mode
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        fake.sleep(.system, w) { fake.setInput("dispext0", nil) }
        run(w, fake, seconds: 120)
        check(fake.builtinActive, "sleep: on while neither is known to show the Mac (\(fake.builtinActions))")
    }
    do {  // one comes back under another ID
        let (w, fake) = managedDesk()
        fake.sleep(.otherIDs, w) { fake.monitors["dispext1"]?.displayID = 7 }
        run(w, fake, seconds: 60)
        fake.actions = []
        fake.setInput("dispext1", 15)
        run(w, fake, seconds: 60)
        fake.setInput("dispext1", 18)
        run(w, fake, seconds: 5)
        check(fake.actions == ["off 7", "on 7"], "sleep: followed under its new ID (\(fake.actions))")
    }
    do {  // used just before the Mac sleeps, and woken with the displays still asleep: the sleep isn't use
        let (w, fake) = managedDesk()
        (fake.idle, fake.powered) = (1, false)
        run(w, fake, seconds: 3)
        w.pause("will sleep")
        fake.now = fake.now.addingTimeInterval(3600)
        fake.idle = 1000
        run(w, fake, seconds: 30)
        check(w.sleeping, "sleep: paused after a wake with the displays asleep")
    }
    do {  // unplugged meanwhile, and powerd never says the displays are awake again: some use of the Mac is enough
        let (w, fake) = managedDesk()
        fake.powered = false
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 600)
        fake.idle = 1
        run(w, fake, seconds: 16)
        check(fake.builtinActions.isEmpty, "sleep: a moment of use isn't enough")
        fake.idle = 1000
        run(w, fake, seconds: 20)
        check(fake.builtinActive, "sleep: the built-in display is on after 16s of use, whatever powerd says")
    }
}
