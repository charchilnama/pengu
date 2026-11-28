import Foundation

// Pure-logic tests for ReactionPolicy: mapping, cooldowns, global gap, priorities, gating, long-vs-short task, late night.
nonisolated(unsafe) var failures = 0
func check(_ c: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if !c() { failures += 1; print("FAIL line \(line): \(msg)") }
}

/// Steps a policy forward in 0.1 s frames until it returns a clip or `maxSeconds` pass.
func run(_ p: inout ReactionPolicy, from t0: Double, _ ctx: ReactionContext, maxSeconds: Double = 3) -> (ReactionPlay, Double)? {
    var t = t0
    while t <= t0 + maxSeconds {
        if let r = p.tick(now: t, ctx: ctx) { return (r, t) }
        t += 0.1
    }
    return nil
}
func busyCtx() -> ReactionContext { var c = ReactionContext(); c.busy = true; return c }

@main struct Tests {
    static func main() {
        // ---- tool use -> typing (busy only), cooldown
        var p = ReactionPolicy()
        p.submit(.toolStarted(.edit), now: 100)
        check(p.tick(now: 100, ctx: ReactionContext()) == nil, "typing needs a busy session")
        p = ReactionPolicy()
        p.submit(.toolStarted(.run), now: 100)
        check(p.tick(now: 100, ctx: busyCtx())?.clip == "typing", "bash while busy -> typing")
        p.submit(.toolStarted(.edit), now: 110)
        check(p.tick(now: 110, ctx: busyCtx()) == nil, "typing cooldown (25 s)")
        p.submit(.toolStarted(.edit), now: 130)
        check(p.tick(now: 130, ctx: busyCtx())?.clip == "typing", "typing again after the cooldown")
        p = ReactionPolicy()
        p.submit(.toolStarted(.other), now: 1)
        check(p.tick(now: 1, ctx: busyCtx()) == nil, "read/search tools do not make it type")
        // typing waits for a walking pet but expires
        p = ReactionPolicy()
        var walking = busyCtx(); walking.walking = true
        p.submit(.toolStarted(.edit), now: 0)
        check(p.tick(now: 1, ctx: walking) == nil && p.tick(now: 2, ctx: busyCtx())?.clip == "typing", "typing waits for the pet to stop walking")
        p = ReactionPolicy()
        p.submit(.toolStarted(.edit), now: 0)
        check(p.tick(now: 10, ctx: busyCtx()) == nil, "stale typing trigger expires")

        // ---- long gap -> thinking
        p = ReactionPolicy()
        p.submit(.turnStarted, now: 0)
        check(p.tick(now: 5, ctx: busyCtx()) == nil, "no thinking before the gap")
        check(p.tick(now: 12.5, ctx: busyCtx())?.clip == "thinking", "quiet agent for 12 s -> thinking")
        check(p.tick(now: 30, ctx: busyCtx()) == nil, "thinking cooldown 45 s")
        check(p.tick(now: 58, ctx: busyCtx())?.clip == "thinking", "thinking again later")
        p = ReactionPolicy(); p.submit(.turnStarted, now: 0)
        check(p.tick(now: 20, ctx: ReactionContext()) == nil, "not busy -> no thinking")
        check(p.tick(now: 700, ctx: busyCtx()) == nil, "an agent silent for 10 min is stale: no loops")
        check(ReactionPolicy.shouldStopBusyLoop(playing: "typing", ctx: ReactionContext()), "typing stops when idle")
        check(ReactionPolicy.shouldStopBusyLoop(playing: "thinking", ctx: busyCtx()) == false, "thinking continues while busy")
        check(ReactionPolicy.shouldStopBusyLoop(playing: "love", ctx: ReactionContext()) == false, "other clips are not stopped")

        // ---- needs you -> waiting (delayed, repeat)
        p = ReactionPolicy()
        var wait = ReactionContext(); wait.cardWaiting = true
        p.submit(.needsYou, now: 0)
        check(p.tick(now: 0.5, ctx: wait) == nil, "waiting starts after the alert look")
        check(p.tick(now: 1.4, ctx: wait) == ReactionPlay(clip: "waiting", priority: 4), "needs you -> waiting")
        check(p.tick(now: 20, ctx: wait) == nil, "no repeat yet")
        check(p.tick(now: 46, ctx: wait)?.clip == "waiting", "gentle reminder after 45 s")
        p = ReactionPolicy(); p.submit(.needsYou, now: 0)
        check(p.tick(now: 2, ctx: ReactionContext()) == nil, "answered already -> no waiting")
        // attention interrupts a busy loop and ignores the global gap
        p = ReactionPolicy()
        p.submit(.toolStarted(.edit), now: 0)
        var c = busyCtx(); check(p.tick(now: 0, ctx: c)?.clip == "typing", "typing first")
        c.reactionPlaying = true; c.playingPriority = 2; c.cardWaiting = true; c.busy = false
        p.submit(.needsYou, now: 1)
        check(p.tick(now: 2.4, ctx: c)?.clip == "waiting", "attention interrupts typing inside the global gap")

        // ---- task finished: short / medium / long
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 4), now: 0)
        check(run(&p, from: 0, ReactionContext()) == nil, "a 4 s turn is not worth a reaction")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: nil), now: 0)
        check(run(&p, from: 0, ReactionContext()) == nil, "unknown duration is treated as short")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 60), now: 0)
        let small = run(&p, from: 0, ReactionContext())
        check(small != nil && ["love", "wink"].contains(small!.0.clip), "60 s turn -> small love / wink: \(String(describing: small))")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 150), now: 0)
        check(run(&p, from: 0, ReactionContext())?.0.clip == "celebrate", "150 s turn -> celebrate")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 149), now: 0)
        check(run(&p, from: 0, ReactionContext())?.0.clip != "celebrate", "149 s turn is not big")
        // love and wink alternate
        p = ReactionPolicy()
        p.submit(.taskFinished(duration: 60), now: 0); let a = run(&p, from: 0, ReactionContext())!.0.clip
        p.submit(.taskFinished(duration: 60), now: 100); let b = run(&p, from: 100, ReactionContext())!.0.clip
        check(a != b, "love / wink alternate: \(a) \(b)")
        // celebrate cooldown
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 300), now: 0)
        _ = run(&p, from: 0, ReactionContext())
        p.submit(.taskFinished(duration: 300), now: 5)
        check(run(&p, from: 5, ReactionContext(), maxSeconds: 6) == nil, "celebrate cooldown 20 s")

        // ---- failures: surprised, repeated -> shiver
        p = ReactionPolicy(); p.submit(.toolFailed, now: 0)
        check(p.tick(now: 0, ctx: ReactionContext())?.clip == "surprised", "tool failure -> surprised")
        p = ReactionPolicy(); p.submit(.denied, now: 0)
        check(p.tick(now: 0, ctx: ReactionContext())?.clip == "surprised", "denied -> surprised")
        p = ReactionPolicy(); p.submit(.taskFailed, now: 0)
        check(p.tick(now: 0, ctx: ReactionContext())?.clip == "surprised", "task failure -> surprised")
        p = ReactionPolicy()
        p.submit(.toolFailed, now: 0); p.submit(.toolFailed, now: 10); p.submit(.toolFailed, now: 20)
        // the first two were queued too; drain them in order of the queue
        var clips: [String] = []
        var t = 20.0
        while t < 120 { if let r = p.tick(now: t, ctx: ReactionContext()) { clips.append(r.clip) }; t += 0.5 }
        check(clips.contains("shiver"), "three failures within 2 min -> shiver: \(clips)")
        p = ReactionPolicy()
        p.submit(.toolFailed, now: 0); p.submit(.toolFailed, now: 200); p.submit(.toolFailed, now: 400)
        check(p.tick(now: 400, ctx: ReactionContext())?.clip == "surprised", "spread-out failures stay surprised")

        // ---- priorities: waiting beats finished beats typing when all are pending
        p = ReactionPolicy()
        p.submit(.toolStarted(.edit), now: 0); p.submit(.taskFinished(duration: 200), now: 0); p.submit(.needsYou, now: 0)
        var all = busyCtx(); all.cardWaiting = true
        check(p.tick(now: 2, ctx: all)?.clip == "waiting", "attention first")
        check(p.tick(now: 9, ctx: all) == nil || true, "(drain)")
        p = ReactionPolicy()
        p.submit(.toolStarted(.edit), now: 0); p.submit(.taskFinished(duration: 200), now: 0)
        check(p.tick(now: 1, ctx: busyCtx())?.clip == "celebrate", "finish beats typing")
        // a playing clip is only interrupted by a higher priority
        p = ReactionPolicy()
        var playing = busyCtx(); playing.reactionPlaying = true; playing.playingPriority = 2
        p.submit(.toolStarted(.edit), now: 0)
        check(p.tick(now: 1, ctx: playing) == nil, "typing does not cut typing")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 200), now: 0)
        check(p.tick(now: 1, ctx: playing)?.clip == "celebrate", "celebrate cuts a busy loop")
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 200), now: 0)
        var foreign = ReactionContext(); foreign.reactionPlaying = true; foreign.playingPriority = ReactionPolicy.foreignPriority
        check(run(&p, from: 0, foreign, maxSeconds: 5) == nil, "previews / chat / built-in reactions are never interrupted")
        p = ReactionPolicy(); p.submit(.needsYou, now: 0)
        var foreignWait = foreign; foreignWait.cardWaiting = true
        check(p.tick(now: 2, ctx: foreignWait) == nil, "even attention does not cut a foreign clip")
        // idle-level clip (ambient 1) is cut by attention, not by typing
        var idlePlaying = busyCtx(); idlePlaying.reactionPlaying = true; idlePlaying.playingPriority = 1
        p = ReactionPolicy(); p.submit(.toolStarted(.edit), now: 0)
        check(p.tick(now: 1, ctx: idlePlaying) == nil, "typing never cuts an idle clip")

        // ---- hard blocks and expiry
        for (name, f) in [("scene", { (c: inout ReactionContext) in c.scenePlaying = true }),
                          ("drag", { c in c.dragging = true }),
                          ("flight", { c in c.flying = true }),
                          ("sleep", { c in c.sleeping = true })] as [(String, (inout ReactionContext) -> Void)] {
            p = ReactionPolicy(); p.submit(.taskFinished(duration: 200), now: 0)
            var c = ReactionContext(); f(&c)
            check(run(&p, from: 0, c, maxSeconds: 5) == nil, "blocked by \(name)")
            check(run(&p, from: 5, ReactionContext(), maxSeconds: 3)?.0.clip == "celebrate", "waits through \(name) and plays after")
        }
        p = ReactionPolicy(); p.submit(.taskFinished(duration: 200), now: 0)
        var sleepy = ReactionContext(); sleepy.sleeping = true
        check(run(&p, from: 0, sleepy, maxSeconds: 20) == nil, "blocked for good while asleep")
        check(run(&p, from: 20, ReactionContext(), maxSeconds: 3) == nil, "...and the trigger expired (15 s)")

        // ---- global gap
        p = ReactionPolicy()
        p.submit(.taskFinished(duration: 60), now: 0)
        _ = run(&p, from: 0, ReactionContext())
        p.submit(.taskFailed, now: 1.5)
        check(p.tick(now: 2, ctx: ReactionContext()) == nil, "6 s global gap holds")
        check(p.tick(now: 7, ctx: ReactionContext())?.clip == "surprised", "...then it plays")
        check(!p.globalGapOK(now: 8), "idle clips respect the gap too")
        check(p.globalGapOK(now: 14), "gap over")
        p.submit(.toolFailed, now: 100); _ = p.tick(now: 100, ctx: ReactionContext())
        p.submit(.toolFailed, now: 101)
        check(p.tick(now: 105.5, ctx: ReactionContext()) == nil, "a short-lived tool failure that missed the gap is dropped (no late reaction)")
        p.notePlayed("stretch", now: 20)
        p.submit(.toolStarted(.edit), now: 21)
        check(p.tick(now: 21, ctx: busyCtx()) == nil, "an idle clip started the gap")

        // ---- gating
        var off = busyCtx(); off.reactToAgents = false
        p = ReactionPolicy(); p.submit(.toolStarted(.edit), now: 0); p.submit(.taskFinished(duration: 300), now: 0)
        p.submit(.toolFailed, now: 0); p.submit(.needsYou, now: 0)
        off.cardWaiting = true
        check(run(&p, from: 0, off, maxSeconds: 5) == nil, "React to agent activity off: no agent clips")
        var thinkOff = busyCtx(); thinkOff.reactToAgents = false
        p = ReactionPolicy(); p.submit(.turnStarted, now: 0)
        check(p.tick(now: 30, ctx: thinkOff) == nil, "toggle off: no thinking either")
        var rm = busyCtx(); rm.reduceMotion = true
        p = ReactionPolicy(); p.submit(.toolStarted(.edit), now: 0); p.submit(.taskFinished(duration: 300), now: 0); p.submit(.toolFailed, now: 0)
        check(run(&p, from: 0, rm, maxSeconds: 5) == nil, "Reduce motion: no typing / celebrate / surprised")
        rm.cardWaiting = true
        p = ReactionPolicy(); p.submit(.needsYou, now: 0)
        check(run(&p, from: 0, rm, maxSeconds: 3)?.0.clip == "waiting", "Reduce motion keeps the small waiting alert")

        // ---- late night tired
        var calm = ReactionContext(); calm.idleCalm = true; calm.hour = 23; calm.roll = 0.1
        p = ReactionPolicy()
        check(p.tick(now: 100, ctx: calm)?.clip == "tired", "23:00, calm, lucky roll -> tired")
        var day = calm; day.hour = 14
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: day) == nil, "daytime: no tired")
        var early = calm; early.hour = 3
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: early)?.clip == "tired", "3 am counts as late night")
        var unlucky = calm; unlucky.roll = 0.9
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: unlucky) == nil, "unlucky roll: no tired (occasionally)")
        check(p.tick(now: 200, ctx: calm) == nil, "checked at most every 10 min")
        check(p.tick(now: 800, ctx: calm)?.clip == "tired", "next check after 10 min")
        check(p.tick(now: 1500, ctx: calm) == nil, "tired cooldown 20 min")
        var notCalm = calm; notCalm.idleCalm = false
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: notCalm) == nil, "not calm: no tired")
        var noIdle = calm; noIdle.idleReactions = false
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: noIdle) == nil, "idle reactions Off: no tired")
        var busyNight = calm; busyNight.busy = true
        p = ReactionPolicy(); check(p.tick(now: 100, ctx: busyNight) == nil, "busy agent: no tired")

        // ---- welcome back
        p = ReactionPolicy(); p.submit(.returned(absence: 3 * 3600, fromSleep: true), now: 0)
        check(run(&p, from: 0, ReactionContext())?.0.clip == "stretch", "waking after hours -> stretch")
        p = ReactionPolicy(); p.submit(.returned(absence: 3 * 3600, fromSleep: false), now: 0)
        check(run(&p, from: 0, ReactionContext())?.0.clip == "wink", "poke after hours -> wink")
        p = ReactionPolicy(); p.submit(.returned(absence: 600, fromSleep: false), now: 0)
        check(run(&p, from: 0, ReactionContext()) == nil, "short absence: nothing")
        var noIdle2 = ReactionContext(); noIdle2.idleReactions = false
        p = ReactionPolicy(); p.submit(.returned(absence: 7200, fromSleep: true), now: 0)
        check(run(&p, from: 0, noIdle2) == nil, "idle reactions Off: no welcome back")

        // ---- the clips the policy names exist in the catalogue naming (kept in sync by hand)
        let names: Set<String> = ["typing", "thinking", "waiting", "celebrate", "love", "wink", "surprised", "shiver", "tired", "stretch"]
        check(Set(ReactionPolicy.cooldowns.keys) == names, "cooldown table covers exactly the clips used")

        if failures == 0 { print("PASS reaction policy tests") } else { print("\(failures) FAILURES"); exit(1) }
    }
}
