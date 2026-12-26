// Monitors switched off with their own button, on the desk from `desk()`. The readings are what two Dell S2721DGF
// reported: 5 when off, with many reads failing, 1 when on, and now and then a 4 while on.
import Foundation

extension FakeSystem {
    /// Switched off with its button: it stays connected and keeps reporting its input.
    func switchOff(_ port: String, reads: [Int?] = []) {
        monitors[port]?.power = MonitorPower.off
        monitors[port]?.powerReads = reads
    }

    /// Switched on: it drops out and reconnects by itself. Its display can't be turned on meanwhile.
    func switchOn(_ port: String, _ watcher: Watcher, dropout: Int = 2) {
        failEnables = 1000
        monitors[port]?.connected = false
        run(watcher, self, seconds: dropout)
        failEnables = 0
        monitors[port]?.connected = true
        monitors[port]?.power = MonitorPower.on
    }
}

func powerChecks() {
    var power = MonitorPower()
    power.read(5, required: 2)
    check(power.mode == nil, "power: one read is not enough")
    for value in [nil, 4, 5] { power.read(value, required: 2) }
    check(power.mode == 5, "power: failed reads and 4 in between don't count")
    for value in [1, 5, 1, 4] { power.read(value, required: 2) }
    check(power.mode == 5, "power: reads that disagree start over")
    power.read(1, required: 2)
    check(power.mode == 1, "power: on again")

    do {  // its display goes off, stays off when it stops answering, and comes back before its power can be read
        let (w, fake) = desk()
        fake.switchOff("dispext1", reads: [5, nil, 5, nil, 5])
        run(w, fake, seconds: 25)
        fake.monitors["dispext1"]?.silent = true
        run(w, fake, seconds: 600)
        check(fake.actions == ["off 2"], "power: switched off turns its display off, and it stays off (\(fake.actions))")
        fake.monitors["dispext1"]?.silent = false
        fake.switchOn("dispext1", w)
        fake.monitors["dispext1"]?.powerReads = [nil, nil, nil, nil, nil]
        run(w, fake, seconds: 10)
        check(fake.online("dispext1"), "power: switched on turns it back on")
        run(w, fake, seconds: 60)
        check(fake.actions.filter { $0 == "off 2" }.count == 1, "power: and it stays on (\(fake.actions))")
    }
    do {  // both off: the last display stays on
        let (w, fake) = desk()
        ["dispext0", "dispext1"].forEach { fake.switchOff($0) }
        run(w, fake, seconds: 120)
        check(fake.actions == ["off 3"], "power: both off keeps the last display on (\(fake.actions))")
    }
    do {  // switched on showing the other computer: away as usual, with its hook; off and on there changes nothing
        let (w, fake) = desk()
        w.config.monitors[1].onAway = "away"
        fake.switchOff("dispext1")
        run(w, fake, seconds: 10)
        check(fake.hooks.isEmpty, "power: switching off runs no hook")
        fake.setInput("dispext1", 15)
        fake.switchOn("dispext1", w, dropout: 0)
        run(w, fake, seconds: 60)
        check(!fake.online("dispext1") && fake.hooks == ["away"], "power: switched on showing another input ends up away (\(fake.actions))")
        let before = fake.actions
        fake.switchOff("dispext1")
        run(w, fake, seconds: 60)
        fake.switchOn("dispext1", w, dropout: 0)
        run(w, fake, seconds: 60)
        check(fake.actions == before, "power: off and on while on another input (\(fake.actions))")
    }
    do {  // a wake doesn't turn it on
        let (w, fake) = desk()
        fake.switchOff("dispext1")
        run(w, fake, seconds: 10)
        w.pause("will sleep")
        fake.graphics = false
        run(w, fake, seconds: 120)
        fake.graphics = true
        run(w, fake, seconds: 60)
        check(fake.actions == ["off 2"], "power: stays off after a wake (\(fake.actions))")
    }
    do {  // mirrored for as long as it is off, silent or not; nothing to do with hooks only
        let (w, fake) = simulation(action: .mirror, hooks: true)
        fake.switchOff("dispext1")
        run(w, fake, seconds: 10)
        fake.display.silent = true
        run(w, fake, seconds: 600)
        check(fake.actions == ["mirror 3 onto 1"], "power: mirrored while off (\(fake.actions))")
        fake.display.silent = false
        fake.switchOn("dispext1", w, dropout: 0)
        run(w, fake, seconds: 20)
        check(fake.actions == ["mirror 3 onto 1", "unmirror 3"] && fake.hooks.isEmpty, "power: mirroring stops once on (\(fake.actions))")
        let (w2, fake2) = simulation(action: .none, hooks: true)
        fake2.switchOff("dispext1")
        run(w2, fake2, seconds: 60)
        check(fake2.actions.isEmpty && fake2.hooks.isEmpty, "power: hooks only: nothing to do")
        fake2.setInput("dispext1", 15)
        fake2.switchOn("dispext1", w2, dropout: 0)
        run(w2, fake2, seconds: 5)
        check(fake2.hooks == ["away"], "power: hooks only: followed as usual once on (\(fake2.hooks))")
    }
}
