import Foundation
import CoreGraphics

nonisolated(unsafe) var failures = 0
func check(_ c: @autoclosure () -> Bool, _ msg: String, line: Int = #line) {
    if !c() { failures += 1; print("FAIL line \(line): \(msg)") }
}

@main struct Tests {
    static func main() {
        let env = SoundEnv()
        let on = SoundPrefs()

        // ---- categories
        check(SoundID.chime.category == .agent && SoundID.attention.category == .agent && SoundID.blip.category == .agent, "agent sounds")
        check(SoundID.chirp.category == .pet && SoundID.pop.category == .pet && SoundID.step.category == .pet, "pet sounds")
        check(SoundID.whoosh.category == .effects && SoundID.thud.category == .effects, "effects sounds")

        // ---- cue mapping
        check(SoundMap.sound(for: .poke)?.id == .chirp, "poke chirps")
        check(SoundMap.sound(for: .agentFinished)?.id == .chime, "finished chime")
        check(SoundMap.sound(for: .agentNeedsYou)?.id == .attention, "needs you attention")
        check(SoundMap.sound(for: .agentError)?.id == .blip, "error blip")
        check(SoundMap.sound(for: .thrown(speed: 900))?.id == .whoosh, "throw whoosh")
        check(SoundMap.sound(for: .wallHit)?.id == .thud && SoundMap.sound(for: .ceilingHit)?.id == .thud, "wall/ceiling thud")
        check(SoundMap.sound(for: .landed(speed: 50)) == nil, "soft landing silent")
        check(SoundMap.sound(for: .landed(speed: 600))?.id == .thud, "hard landing thud")
        check(SoundMap.sound(for: .bounced(speed: 60)) == nil && SoundMap.sound(for: .bounced(speed: 400))?.id == .thud, "bounce threshold")
        let soft = SoundMap.sound(for: .landed(speed: 200))!.gain, hard = SoundMap.sound(for: .landed(speed: 900))!.gain
        check(soft < hard && hard <= 1, "thud loudness grows with speed")
        check(SoundMap.sound(for: .clip("love"))?.id == .chirp, "love clip chirp")
        check(SoundMap.sound(for: .clip("celebrate"))?.id == .pop, "celebrate pop")
        check(SoundMap.sound(for: .clip("surprised"))?.id == .blip, "surprised blip")
        check(SoundMap.sound(for: .clip("dance")) == nil && SoundMap.sound(for: .clip("fall.cape")) == nil, "other clips silent")
        check(SoundMap.sound(for: .footstep)?.id == .step, "footstep")

        // ---- PetEvent -> cue
        check(SoundEvents.cue(for: .poke) == .poke, "event poke")
        check(SoundEvents.cue(for: .agent(.finished)) == .agentFinished, "event finished")
        check(SoundEvents.cue(for: .agent(.working)) == nil && SoundEvents.cue(for: .agent(.quiet)) == nil, "working/quiet silent")
        check(SoundEvents.cue(for: .thrown(velocity: CGVector(dx: 300, dy: 400))) == .thrown(speed: 500), "thrown speed")
        check(SoundEvents.cue(for: .wallSplat(side: -1)) == .wallHit && SoundEvents.cue(for: .ceilingBonk) == .ceilingHit, "splat/bonk")
        check(SoundEvents.cue(for: .react("love")) == .clip("love"), "react clip")
        check(SoundEvents.cue(for: .pickedUp) == nil && SoundEvents.cue(for: .settled) == nil && SoundEvents.cue(for: .fellAsleep) == nil, "quiet events")

        // ---- defaults
        check(on.enabled && on.volume == 0.35 && on.agent && on.pet && on.effects && !on.steps && !on.quiet.enabled, "defaults")
        let ud = UserDefaults(suiteName: "pengu.sound.test")!
        ud.removePersistentDomain(forName: "pengu.sound.test")
        check(SoundPrefs.load(from: ud) == SoundPrefs(), "load defaults")
        ud.set(false, forKey: SoundPrefs.enabledKey); ud.set(5.0, forKey: SoundPrefs.volumeKey); ud.set(true, forKey: SoundPrefs.stepsKey)
        ud.set(true, forKey: SoundPrefs.quietKey); ud.set(23, forKey: SoundPrefs.quietStartKey); ud.set(99, forKey: SoundPrefs.quietEndKey)
        let l = SoundPrefs.load(from: ud)
        check(!l.enabled && l.volume == 1 && l.steps && l.quiet.enabled && l.quiet.startMinute == 23 * 60 && l.quiet.endMinute == 23 * 60, "load + clamp")
        SoundPrefs.reset(in: ud)
        check(SoundPrefs.load(from: ud) == SoundPrefs(), "reset restores defaults")
        ud.removePersistentDomain(forName: "pengu.sound.test")

        // ---- gate: play and volume
        var g = SoundGate()
        if case .play(let gain) = g.request(.chime, gain: 1, now: 0, prefs: on, env: env) { check(abs(gain - 0.35 * 0.75) < 1e-9, "gain = volume * base") } else { check(false, "chime plays") }

        // ---- cooldown
        check(g.request(.chime, gain: 1, now: 1, prefs: on, env: env) == .skip(.cooldown), "cooldown blocks")
        check(g.request(.chime, gain: 1, now: 3.1, prefs: on, env: env) != .skip(.cooldown), "cooldown expires")
        check(g.request(.thud, gain: 1, now: 3.1, prefs: on, env: env) != .skip(.cooldown), "cooldowns are per sound")

        // ---- suppression (pop after chime, blip after attention)
        var s = SoundGate()
        _ = s.request(.chime, gain: 1, now: 0, prefs: on, env: env)
        check(s.request(.pop, gain: 1, now: 0.5, prefs: on, env: env) == .skip(.suppressed), "pop suppressed right after chime")
        check(s.request(.pop, gain: 1, now: 3, prefs: on, env: env) != .skip(.suppressed), "pop fine later")
        _ = s.request(.attention, gain: 1, now: 10, prefs: on, env: env)
        check(s.request(.blip, gain: 1, now: 10.5, prefs: on, env: env) == .skip(.suppressed), "blip suppressed after attention")

        // ---- gating
        func decide(_ id: SoundID, _ p: SoundPrefs, _ e: SoundEnv) -> SoundDecision {
            var gg = SoundGate(); return gg.request(id, gain: 1, now: 100, prefs: p, env: e)
        }
        var p = on; p.enabled = false
        check(decide(.chirp, p, env) == .skip(.off), "master off")
        p = on; p.agent = false
        check(decide(.chime, p, env) == .skip(.category) && decide(.chirp, p, env) != .skip(.category), "category off only that category")
        p = on; p.pet = false; check(decide(.chirp, p, env) == .skip(.category), "pet off")
        p = on; p.effects = false; check(decide(.whoosh, p, env) == .skip(.category), "effects off")
        check(decide(.step, on, env) == .skip(.steps), "steps off by default")
        p = on; p.steps = true; check(decide(.step, p, env) != .skip(.steps), "steps on when asked")
        p = on; p.volume = 0; check(decide(.chirp, p, env) == .skip(.silentVolume), "zero volume")
        var e = env; e.macMuted = true; check(decide(.chime, on, e) == .skip(.muted), "Mac muted")
        e = env; e.sleeping = true; check(decide(.chime, on, e) == .skip(.sleeping), "sleeping")
        e = env; e.musicPlaying = true; check(decide(.chime, on, e) == .skip(.music), "music playing")
        p = on; p.quiet = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        e = env; e.minuteOfDay = 23 * 60; check(decide(.chime, p, e) == .skip(.quietHours), "quiet hours at 23:00")
        e.minuteOfDay = 3 * 60; check(decide(.chime, p, e) == .skip(.quietHours), "quiet hours at 03:00 (wraps)")
        e.minuteOfDay = 12 * 60; check(decide(.chime, p, e) != .skip(.quietHours), "not quiet at noon")
        p.quiet.enabled = false; e.minuteOfDay = 23 * 60; check(decide(.chime, p, e) != .skip(.quietHours), "quiet hours off by default behaviour")

        // ---- quiet hours windows
        let day = QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 17 * 60)
        check(day.contains(minuteOfDay: 9 * 60) && !day.contains(minuteOfDay: 17 * 60) && !day.contains(minuteOfDay: 8 * 60), "same-day window edges")
        check(!QuietHours(enabled: true, startMinute: 600, endMinute: 600).contains(minuteOfDay: 600), "empty window")

        // ---- a skipped sound does not start a cooldown
        var m = SoundGate()
        e = env; e.macMuted = true
        _ = m.request(.chime, gain: 1, now: 0, prefs: on, env: e)
        check(m.request(.chime, gain: 1, now: 0.1, prefs: on, env: env) != .skip(.cooldown), "skipped sound leaves no cooldown")

        // ---- step detector
        var sd = StepDetector()
        check(!sd.update(phase: 0.2, walking: true), "first frame no step")
        check(!sd.update(phase: 0.9, walking: true), "same step")
        check(sd.update(phase: 1.05, walking: true), "foot lands at integer phase")
        check(!sd.update(phase: 1.5, walking: false), "not walking no step")
        check(!sd.update(phase: 2.2, walking: true), "restart after stop does not step")

        // ---- synthesis sanity
        for id in SoundID.allCases {
            let x = SoundSynth.samples(for: id)
            let dur = Double(x.count) / SoundSynth.sampleRate
            let peak = x.reduce(0) { max($0, abs($1)) }
            check(dur >= 0.04 && dur <= 1.5, "\(id) duration \(dur)")
            check(x.allSatisfy { $0.isFinite }, "\(id) finite")
            check(peak > 0.5 && peak <= SoundSynth.peakLevel + 1e-4, "\(id) peak \(peak)")
            check(abs(x.first!) < 0.02 && abs(x.last!) < 0.02, "\(id) silent edges")
            check(x == SoundSynth.samples(for: id), "\(id) deterministic")
        }

        // ---- warm engine policy
        var w = SoundWarmPolicy()
        let ok = WarmInputs()
        check(!w.shouldRun(now: 1000, ok), "no activity yet: engine not warm")
        w.noteActivity(now: 1000)
        check(w.shouldRun(now: 1000, ok) && w.shouldRun(now: 1089, ok), "warm after activity, up to the idle timeout")
        check(!w.shouldRun(now: 1090.1, ok), "stops after 90 s idle")
        w.noteActivity(now: 1080)
        check(w.shouldRun(now: 1150, ok), "activity extends the timer")
        for (name, mut) in [("sounds off", { (i: inout WarmInputs) in i.soundsOn = false }), ("volume zero", { $0.volumeOn = false }),
                            ("muted", { $0.macMuted = true }), ("sleeping", { $0.sleeping = true }),
                            ("quiet hours", { $0.quietHours = true }), ("music", { $0.musicPlaying = true })] as [(String, (inout WarmInputs) -> Void)] {
            var i = ok; mut(&i)
            check(!w.shouldRun(now: 1150, i), "stops/does not run when \(name)")
        }
        var f = SoundWarmPolicy()
        f.noteActivity(now: 10)
        check(f.mayAttemptStart(now: 10), "may start initially")
        f.startFailed(now: 10)
        check(!f.mayAttemptStart(now: 14.9) && f.mayAttemptStart(now: 15.0), "failed start retries after 5 s backoff")
        f.startSucceeded()
        check(f.mayAttemptStart(now: 11), "success clears the backoff")
        var pv = SoundWarmPolicy()
        pv.force(now: 50)
        var off = WarmInputs(); off.soundsOn = false; off.sleeping = true
        check(pv.shouldRun(now: 53, off) && !pv.shouldRun(now: 54.5, off), "Preview forces the engine for a few seconds despite switches")
        check(SoundWarmPolicy.lead(engineAge: nil) == 0.025 && SoundWarmPolicy.lead(engineAge: 0.2) == 0.025
              && SoundWarmPolicy.lead(engineAge: 5) == 0, "start lead only right after a (re)start")

        // ---- node picking (never queue behind a busy node; steps never starve real sounds)
        check(NodePicker.pick(busyUntil: [], now: 0, isStep: false) == nil, "no nodes")
        check(NodePicker.pick(busyUntil: [0, 0, 0, 0], now: 5, isStep: false) == .init(index: 0, steal: false), "free node")
        check(NodePicker.pick(busyUntil: [9, 3, 9, 9], now: 5, isStep: false) == .init(index: 1, steal: false), "the free one is chosen")
        check(NodePicker.pick(busyUntil: [9, 8, 7, 9], now: 5, isStep: false) == .init(index: 2, steal: true), "all busy: take over the one ending first")
        check(NodePicker.pick(busyUntil: [9, 8, 7, 9], now: 5, isStep: true) == nil, "all busy: footstep dropped")
        check(NodePicker.pick(busyUntil: [9, 9, 9, 3], now: 5, isStep: true) == nil, "one free node is kept for real sounds")
        check(NodePicker.pick(busyUntil: [9, 9, 3, 2], now: 5, isStep: true) == .init(index: 3, steal: false), "two free: footstep may use one")
        // simulated walk: 6 footsteps/s for 3 s over a long chime never takes the last node or steals
        var busy = [0.0, 0.0, 0.0, 0.0]; var steals = 0, played = 0
        busy[0] = 100  // a chime
        var t = 0.0
        var gate = SoundGate(); let stepsOn = { var p = SoundPrefs(); p.steps = true; return p }()
        while t < 3 {
            if case .play = gate.request(.step, gain: 1, now: t, prefs: stepsOn, env: SoundEnv()),
               let p = NodePicker.pick(busyUntil: busy, now: t, isStep: true) {
                if p.steal { steals += 1 }; busy[p.index] = t + 0.05; played += 1
            }
            t += 1.0 / 6
        }
        check(steals == 0 && played >= 8 && played <= 18, "6 steps/s are capped (cooldown 0.18 s) and never steal (played \(played))")
        check(SoundID.step.cooldown >= 0.18, "step cooldown caps the rate")

        if failures == 0 { print("PASS sounds") } else { print("FAILED: \(failures)"); exit(1) }
    }
}
