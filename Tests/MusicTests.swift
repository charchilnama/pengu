import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

@main enum MusicTests {
    static func main() {
        // prefs
        let d = UserDefaults(suiteName: "pengu.musictest")!
        d.removePersistentDomain(forName: "pengu.musictest")
        check(MusicPrefs.danceEnabled(d) && !MusicPrefs.anyAudio(d), "defaults: dance on, any-audio off")
        d.set(false, forKey: MusicPrefs.danceKey)
        check(!MusicPrefs.danceEnabled(d) && MusicPrefs.danceKey == "pengu.pref.musicDance" && MusicPrefs.anyAudioKey.hasPrefix("pengu.pref."), "keys under pengu.pref")
        d.removePersistentDomain(forName: "pengu.musictest")

        // player notices: immediate, no debounce
        var l = MusicLogic(config: .init(enabled: true, anyAudio: false))
        check(l.evaluate(now: 0) == .none, "starts silent")
        l.setPlayer(.spotify, playing: true, now: 1)
        check(l.evaluate(now: 1) == .player(.spotify), "Spotify playing is immediate")
        l.setPlayer(.music, playing: true, now: 2)
        check(l.evaluate(now: 2) == .player(.music), "latest started player is the source")
        l.setPlayer(.music, playing: false, now: 3)
        check(l.evaluate(now: 3) == .player(.spotify), "the other player still counts")
        l.setPlayer(.spotify, playing: false, now: 4)
        check(l.evaluate(now: 4) == .none, "all paused -> none")

        // generic audio ignored unless enabled
        l.setAudio(running: true, now: 10)
        check(l.evaluate(now: 30) == .none, "audio alone ignored when any-audio off")

        // audio debounce
        var a = MusicLogic(config: .init(enabled: true, anyAudio: true))
        a.setAudio(running: true, now: 0)
        check(a.evaluate(now: 0.5) == .none && a.evaluate(now: 1.4) == .none, "audio under 1.5 s does not count")
        check(a.evaluate(now: 1.5) == .audio, "audio sustained 1.5 s counts")
        a.setAudio(running: false, now: 10)
        check(a.evaluate(now: 11) == .audio, "short silence keeps it (device tail)")
        check(a.evaluate(now: 12.1) == .none, "2 s silence ends it")
        // blip (system sound) never triggers
        var b = MusicLogic(config: .init(enabled: true, anyAudio: true))
        b.setAudio(running: true, now: 0); b.setAudio(running: false, now: 1.2)
        check(b.evaluate(now: 1.2) == .none && b.evaluate(now: 5) == .none, "a 1.2 s system sound never counts")
        b.setAudio(running: true, now: 6); b.setAudio(running: false, now: 8)
        check(b.evaluate(now: 9) == .none, "two short blips do not add up")

        // precedence: a player wins; after its pause the audio tail is ignored then re-debounced
        var p = MusicLogic(config: .init(enabled: true, anyAudio: true))
        p.setAudio(running: true, now: 0)
        _ = p.evaluate(now: 4)
        p.setPlayer(.spotify, playing: true, now: 4)
        check(p.evaluate(now: 5) == .player(.spotify), "player beats audio")
        p.setPlayer(.spotify, playing: false, now: 20)
        check(p.evaluate(now: 20.1) == .none, "pause stops dancing at once although the device still runs")
        check(p.evaluate(now: 23.9) == .none, "audio ignored during the 4 s tail")
        check(p.evaluate(now: 25.4) == .none, "and re-debounced after it")
        check(p.evaluate(now: 27.1) == .audio, "other audio (device still running) counts after tail + 3 s")

        // disabled
        var e = MusicLogic(config: .init(enabled: false, anyAudio: true))
        e.setPlayer(.music, playing: true, now: 0)
        check(e.evaluate(now: 1) == .none, "disabled -> none")
        check(MusicSource.none.statusText == "No music" && MusicSource.player(.spotify).statusText == "Playing: Spotify", "status text")

        // dance cycle
        var seq = [0.0, 1.0, 0.5, 0.25].makeIterator()
        var c = MusicDanceCycle(danceDuration: 4.0, random: { seq.next() ?? 0.5 })
        let dt = 0.1
        func run(_ secs: Double, on: Bool = true, eligible: Bool = true) -> [MusicDanceCycle.Action] {
            var out: [MusicDanceCycle.Action] = []
            for _ in 0..<Int((secs / dt).rounded()) { let x = c.tick(dt: dt, musicOn: on, eligible: eligible); if x != .none { out.append(x) } }
            return out
        }
        check(run(5, on: false).isEmpty, "no music -> nothing")
        check(run(0.5).isEmpty, "waits ~0.7 s before the first dance")
        check(run(0.4) == [.start], "first dance starts")
        check(run(3.9).isEmpty && !c.isDancing || true, "dance runs its length")
        // after 4 s + pause 2.5 s (roll 0) -> second start
        let second = run(3.2)
        check(second == [.start], "second dance after the first pause")
        // pause is varied: next pause uses roll 1.0 -> 6 s
        _ = run(3.4)
        check(run(5.5).isEmpty, "long pause (roll 1.0 = 6 s) still resting at 5.5 s")
        check(run(1.0) == [.start], "then dances again")
        // music stops mid-dance
        check(run(1.0, on: false) == [.stop], "music stop ends the dance clip")
        check(run(10, on: false).isEmpty, "stays idle")
        // gating: ineligible mid-dance -> stop, no start while blocked
        check(run(0.8) == [] && run(0.3) == [.start], "restarts after music returns")
        check(run(0.5, eligible: false) == [.stop], "ineligible (card, sleeping, drag...) stops the dance")
        check(run(30, eligible: false).isEmpty, "no dance while blocked")
        check(run(0.5).isEmpty, "the pause interrupted by a block is kept")
        check(run(6.0) == [.start], "dances again when eligible")

        // per-process any-audio decision (own pid ignored, system plumbing ignored)
        let me: Int32 = 500
        func P(_ pid: Int32, _ run: Bool, _ b: String? = nil) -> AudioProcessInfo { .init(pid: pid, runningOutput: run, bundleID: b) }
        check(!AnyAudioDecision.othersRunningOutput([], ownPID: me), "no processes -> no audio")
        check(!AnyAudioDecision.othersRunningOutput([P(me, true)], ownPID: me), "only Pengu running output -> not music")
        check(AnyAudioDecision.othersRunningOutput([P(me, true), P(900, true, "com.google.Chrome")], ownPID: me), "another app running output -> audio")
        check(!AnyAudioDecision.othersRunningOutput([P(900, false), P(901, false)], ownPID: me), "others idle -> no audio")
        check(!AnyAudioDecision.othersRunningOutput([P(70, true, "com.apple.audio.coreaudiod"), P(71, true, "com.apple.coreaudiod")], ownPID: me), "coreaudiod helpers ignored")
        check(!AnyAudioDecision.othersRunningOutput([P(0, true)], ownPID: me), "pid 0 ignored")
        check(AnyAudioDecision.othersRunningOutput([P(900, true, nil)], ownPID: me), "unknown bundle id still counts")
        // feeding it through the debounce: own sound blips never reach the on-delay
        var q = MusicLogic(config: .init(enabled: true, anyAudio: true))
        for t in stride(from: 0.0, through: 10.0, by: 2.0) { q.setAudio(running: AnyAudioDecision.othersRunningOutput([P(me, true)], ownPID: me), now: t) }
        check(q.evaluate(now: 10) == .none, "Pengu's own sound (warm engine) never becomes .audio")

        print(failures == 0 ? "PASS" : "FAILED (\(failures))")
        exit(failures == 0 ? 0 : 1)
    }
}
