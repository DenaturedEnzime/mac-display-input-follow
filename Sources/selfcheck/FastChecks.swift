// How quickly `manageBuiltin` reacts on the desk from `managedDesk()`, and what must not make it react.
import Foundation

/// Runs until the built-in display is on (or off): after how many seconds, and whether some display was on all along.
func wait(_ w: Watcher, _ fake: FakeSystem, builtin on: Bool) -> (seconds: Int, covered: Bool) {
    var covered = true
    for second in 1...120 {
        run(w, fake, seconds: 1)
        covered = covered && fake.realActive > 0
        if fake.builtinActive == on { return (second, covered) }
    }
    return (.max, covered)
}

func fastChecks() {
    for apart in [0, 30] {  // both switched off, then one on again
        let (w, fake) = managedDesk()
        fake.changeTakes = 2
        fake.switchOff("dispext0")
        run(w, fake, seconds: apart)
        fake.switchOff("dispext1")
        let on = wait(w, fake, builtin: true)
        check(on.seconds <= 8 && on.covered, "fast: switched off \(apart)s apart: the built-in display is on quickly, with no moment without one (\(on))")
        run(w, fake, seconds: 60)
        check(fake.builtinActions == ["on 1"] && fake.realActive == 1, "fast: switched off \(apart)s apart: then theirs are off (\(fake.actions))")
        fake.switchOn("dispext1", w)
        let off = wait(w, fake, builtin: false)
        check(off.seconds <= 20, "fast: off again soon after one is switched on (\(off.seconds)s)")
    }
    do {  // the other one shows another computer, so the built-in display stays off
        let (w, fake) = managedDesk()
        fake.setInput("dispext0", 15)
        run(w, fake, seconds: 30)
        fake.switchOff("dispext1")
        run(w, fake, seconds: 60)
        check(fake.actions == ["off 3", "off 2"], "fast: the last display doesn't wait for one that stays off (\(fake.actions))")
    }
    do {  // one switched off and the other gone, but back in a moment
        let (w, fake) = managedDesk()
        fake.switchOff("dispext0")
        run(w, fake, seconds: 30)
        fake.unplug("dispext1")
        run(w, fake, seconds: 7)
        fake.plugIn("dispext1")
        run(w, fake, seconds: 30)
        check(fake.builtinActions.isEmpty, "fast: not for one that drops out (\(fake.actions))")
    }
    do {  // switched on, then silent before it was in use for long
        let (w, fake) = managedDesk()
        ["dispext0", "dispext1"].forEach { fake.switchOff($0) }
        run(w, fake, seconds: 60)
        fake.switchOn("dispext1", w)
        run(w, fake, seconds: 4)
        fake.monitors["dispext1"]?.silent = true
        run(w, fake, seconds: 120)
        check(fake.builtinActions == ["on 1"], "fast: stays on for one that goes silent (\(fake.builtinActions))")
    }
}
