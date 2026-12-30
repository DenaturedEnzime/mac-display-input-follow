// Monitors unplugged and plugged back in, on the desk from `managedDesk()`.
import Foundation

func unplugChecks() {
    for gone in [10, 3600] {  // unplugged after its display couldn't be turned on for a while, just after a try
        let (w, fake) = managedDesk()
        fake.failEnables = 1000
        fake.monitors["dispext0"]?.online = false
        run(w, fake, seconds: 125)
        fake.actions = []
        fake.unplug("dispext0")
        run(w, fake, seconds: gone)
        check(fake.actions.isEmpty, "unplug: gone for \(gone)s: nothing is tried (\(fake.actions.count) tries)")
        fake.failEnables = 0
        fake.monitors["dispext0"]?.connected = true  // its display still off
        run(w, fake, seconds: 5)
        check(fake.online("dispext0"), "unplug: gone for \(gone)s: on once plugged back in (\(fake.actions))")
    }
    for gone in [4, 60] {  // gone for a while while showing the other computer; its first readings after that fail
        let (w, fake) = managedDesk()
        fake.setInput("dispext0", 15)
        run(w, fake, seconds: 60)
        fake.actions = []
        fake.unplug("dispext0")
        run(w, fake, seconds: gone)
        fake.failEnables = 0
        fake.monitors["dispext0"]?.connected = true
        fake.monitors["dispext0"]?.silent = true
        run(w, fake, seconds: 5)
        fake.monitors["dispext0"]?.silent = false
        run(w, fake, seconds: 60)
        check(fake.actions.isEmpty, "unplug: gone for \(gone)s while away changes nothing (\(fake.actions))")
    }
    for restarted in [false, true] {  // back on a port that wasn't used before, where its display is still off
        var (w, fake) = managedDesk()
        fake.setInput("dispext0", 15)
        run(w, fake, seconds: 60)
        fake.unplug("dispext0")
        if restarted { w = Watcher(system: fake, config: w.config) }
        run(w, fake, seconds: 600)
        fake.failEnables = 0
        fake.monitors["dispext2"] = fake.monitors.removeValue(forKey: "dispext0")
        fake.monitors["dispext2"]?.connected = true
        fake.setInput("dispext2", 17)
        run(w, fake, seconds: 10)
        check(fake.online("dispext2"), "unplug: on once plugged into another port, restarted \(restarted) (\(fake.actions))")
    }
    do {  // both away, unplugged and plugged back in one after the other: macOS turns them on, not another app
        let (w, fake) = managedDesk()
        bothAway(w, fake)
        fake.unplug("dispext0", "dispext1")
        run(w, fake, seconds: 30)
        fake.plugIn("dispext1")
        run(w, fake, seconds: 45)
        fake.monitors["dispext0"]?.connected = true
        run(w, fake, seconds: 2)
        fake.plugIn("dispext0")
        run(w, fake, seconds: 60)
        check(!w.noneLeftUndone && fake.realActive == 0, "unplug: both away again once plugged back in (\(fake.actions))")
    }
}
