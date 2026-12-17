import Foundation
import CoreGraphics

@main struct CoupleLogicTests {
    nonisolated(unsafe) static var failed = 0
    static func check(_ ok: Bool, _ name: String) { if ok { print("  ok  \(name)") } else { print("  FAIL \(name)"); failed += 1 } }
    static func main() {
        let r: ClosedRange<CGFloat> = 0...1000
        // delay ranges
        for f in CoupleFrequency.allCases {
            let lo = CoupleLogic.nextVisitDelay(f, roll: 0), hi = CoupleLogic.nextVisitDelay(f, roll: 1)
            check(lo == f.delayRange.lowerBound && hi == f.delayRange.upperBound, "delay range \(f.rawValue)")
        }
        check(CoupleFrequency.often.delayRange.upperBound < CoupleFrequency.rare.delayRange.lowerBound, "often is faster than rare")
        // meet spot
        let gap = CoupleLogic.sideGap(panelWidth: 200)
        let a = CoupleLogic.meetSpot(hostX: 500, range: r, gap: gap, preferRight: true)
        check(a.visitorOnRight && a.x == 500 + gap, "prefers right when it fits")
        let b = CoupleLogic.meetSpot(hostX: 500, range: r, gap: gap, preferRight: false)
        check(!b.visitorOnRight && b.x == 500 - gap, "prefers left when it fits")
        let c = CoupleLogic.meetSpot(hostX: 990, range: r, gap: gap, preferRight: true)
        check(!c.visitorOnRight && c.x == 990 - gap, "falls back to the left at the right edge")
        let d = CoupleLogic.meetSpot(hostX: 5, range: r, gap: gap, preferRight: false)
        check(d.visitorOnRight && d.x == 5 + gap, "falls back to the right at the left edge")
        let e = CoupleLogic.meetSpot(hostX: 500, range: 480...520, gap: gap, preferRight: true)
        check(e.x >= 480 && e.x <= 520, "result stays inside a tiny range")
        // script
        for i in 0..<20 {
            let s = CoupleLogic.script(rolls: [Double(i) / 20, Double((i * 7) % 20) / 20, Double((i * 3) % 20) / 20, 0.5])
            check(s.first == .clip(CoupleLogic.meetClip, seconds: 2.6) && { if case .clip(let n, _) = s.last! { return n == CoupleLogic.waveClip }; return false }(),
                  "script \(i) starts with meet and ends with goodbye")
        }
        check(CoupleLogic.script(rolls: []).count >= 3, "script with no rolls still works")
        // walk together
        let w = CoupleLogic.walkTargets(leftX: 300, rightX: 400, range: r, distance: 200)
        check(w.direction == 1 && w.left == 500 && w.right == 600, "walks toward the side with more room")
        let w2 = CoupleLogic.walkTargets(leftX: 600, rightX: 700, range: r, distance: 500)
        check(w2.direction == -1 && w2.left == 100 && w2.right == 200, "walks left when more room there and clamps the distance")
        let w3 = CoupleLogic.walkTargets(leftX: 0, rightX: 1000, range: r, distance: 300)
        check(w3.left == 0 && w3.right == 1000, "no room: no move")
        check(w.right - w.left == 100, "gap kept while walking")
        // clip names
        check(CoupleLogic.clipName("couple-hold", partnerOnRight: true) == "couple-hold", "clip name, partner right")
        check(CoupleLogic.clipName("couple-hold", partnerOnRight: false) == "couple-hold-l", "clip name, partner left")
        check(CoupleRole.him.other == .her && CoupleRole.her.other == .him, "roles")
        // ---- round 2: mood, selection, reactions
        func ep(_ id: String, _ kind: CoupleSceneKind, w: Double = 1, anger: ClosedRange<Double> = 0...1, hammer: Bool = false) -> CoupleEpisode {
            var e = CoupleEpisode(id: id, title: id, kind: kind, steps: [.wait(seconds: 1)])
            e.weight = w; e.angerRange = anger; e.usesHammer = hammer
            return e
        }
        let cat = [ep("F1", .fun), ep("F2", .fun, w: 3), ep("T1", .tease), ep("X1", .fight, anger: 0.5...1, hammer: true),
                   ep("M1", .makeUp, anger: 0.2...1), ep("W1", .cozy, anger: 0...0.3), ep("G1", .greeting), ep("R1", .reaction)]
        // anger range
        for i in 0..<30 {
            let q = Double(i) / 30
            let calm = CoupleLogic.pickEpisode(cat, anger: 0, hammerOn: true, lastID: nil, lastKind: nil, familyRoll: q, sceneRoll: q)!
            check(calm.angerRange.contains(0) && calm.kind != .greeting && calm.kind != .reaction, "calm pick \(i) is allowed at anger 0")
            let mad = CoupleLogic.pickEpisode(cat, anger: 0.9, hammerOn: true, lastID: nil, lastKind: nil, familyRoll: q, sceneRoll: q)!
            check(mad.angerRange.contains(0.9), "angry pick \(i) respects the anger range")
            let nh = CoupleLogic.pickEpisode(cat, anger: 0.9, hammerOn: false, lastID: nil, lastKind: nil, familyRoll: q, sceneRoll: q)!
            check(!nh.usesHammer, "hammer off pick \(i) has no hammer")
        }
        check(CoupleLogic.pickEpisode(cat, anger: 0, hammerOn: true, lastID: nil, lastKind: nil, forceKind: .fight, familyRoll: 0, sceneRoll: 0) == nil, "no fight scene when calm")
        // no immediate repeat
        for i in 0..<20 {
            let q = Double(i) / 20
            check(CoupleLogic.pickEpisode(cat, anger: 0, hammerOn: true, lastID: "F2", lastKind: .fun, forceKind: .fun, familyRoll: q, sceneRoll: q)?.id == "F1", "no repeat of the last scene \(i)")
        }
        check(CoupleLogic.pickEpisode([ep("A", .fun)], anger: 0, hammerOn: true, lastID: "A", lastKind: .fun, familyRoll: 0, sceneRoll: 0) == nil, "a single scene is not repeated")
        // after a fight comes a make-up
        check(CoupleLogic.pickEpisode(cat, anger: 0.8, hammerOn: true, lastID: "X1", lastKind: .fight, familyRoll: 0.5, sceneRoll: 0.5)?.kind == .makeUp, "make-up follows a fight")
        // weights: F2 (3) is picked about three times as often as F1 (1) inside the fun family
        var f2 = 0
        for i in 0..<100 { if CoupleLogic.pickEpisode(cat, anger: 0, hammerOn: true, lastID: nil, lastKind: nil, forceKind: .fun, familyRoll: 0, sceneRoll: (Double(i) + 0.5) / 100)?.id == "F2" { f2 += 1 } }
        check(f2 == 75, "weights respected (\(f2) of 100 for weight 3 vs 1)")
        check(CoupleLogic.pickGreeting(cat, roll: 0.3)?.id == "G1" && CoupleLogic.pickGreeting([], roll: 0) == nil, "greeting pick")
        // slots
        check(CoupleLogic.planSlots(frequency: .off, length: .long, rolls: [0.9, 0, 0, 0]).allSatisfy { $0 == .classic }, "scenes off: only cuddles")
        check(CoupleLogic.planSlots(frequency: .often, length: .short, rolls: [0.9, 0.1]) == [.scene], "short visit = one slot")
        for len in CoupleVisitLength.allCases {
            for i in 0..<10 {
                let n = CoupleLogic.planSlots(frequency: .sometimes, length: len, rolls: [Double(i) / 10, 0.5, 0.5, 0.5]).count
                check(len.slots.contains(n), "slot count \(len.rawValue) \(i)")
            }
        }
        check(CoupleLogic.classicSteps(roll: 0.1) == [.play(base: "couple-nuzzle", seconds: 3.8)], "classic nuzzle")
        // clip resolution
        let have: Set<String> = ["a", "a-l", "b-him", "b-her", "b-him-l", "b-her-l", "c", "d-him", "d-him-l", "d-her"]
        check(CoupleLogic.resolveClip("a", role: .him, exists: have.contains) == "a", "symmetric clip")
        check(CoupleLogic.resolveClip("b", role: .her, exists: have.contains) == "b-her", "asymmetric clip")
        check(CoupleLogic.resolveClip("zz", role: .her, exists: have.contains) == nil, "unknown clip")
        let gaps = CoupleLogic.clipGaps([.play(base: "a", seconds: 1), .play(base: "b", seconds: 1), .play(base: "c", seconds: 1), .play(base: "d", seconds: 1), .play(base: "zz", seconds: 1)], exists: have.contains)
        check(gaps.count == 4 && gaps.contains { $0.hasPrefix("c: missing") || $0.contains("c-l") } && gaps.contains { $0.contains("d-her-l") } && gaps.contains { $0.hasPrefix("zz") }, "clip gaps found: \(gaps)")
        // anger decays to 0 within the limit, never stays
        var m = CoupleMood()
        m.advance(to: 1_000_000)
        m.bumpAnger(1)
        m.advance(to: 1_000_000 + 100)
        check(m.anger > 0.4 && m.anger < 0.6, "anger half way after 100 s")
        m.advance(to: 1_000_000 + CoupleMood.angerSecondsToCalm + 1)
        check(m.anger == 0 && CoupleMood.angerSecondsToCalm <= 240, "anger is 0 within 4 minutes")
        m.bumpAnger(5); check(m.anger == 1, "anger clamps at 1"); m.bumpAnger(-5); check(m.anger == 0, "anger clamps at 0")
        m.bumpAnger(0.9); m.calmAfterAbort(); check(m.anger <= 0.35, "abort calms her")
        // affinity
        var am = CoupleMood()
        am.advance(to: 86400 * 100)
        let a0 = am.affinity
        am.add(.taskFinished); am.add(.visit); am.add(.poke); am.add(.hug)
        check(am.affinity > a0 && am.affinity <= 1, "affinity rises with events")
        let before = am.affinity
        am.advance(to: 86400 * 101 + 5)
        check(am.affinity < before, "affinity decays daily")
        am.advance(to: 86400 * 101 + 3600)
        let same = am.affinity
        am.advance(to: 86400 * 101 + 7200)
        check(am.affinity == same, "no second decay on the same day")
        for _ in 0..<100 { am.add(.taskFinished) }
        check(am.affinity == 1 && am.visitDelayFactor == 0.6, "affinity caps at 1, visits 40 % sooner")
        check(CoupleMood(anger: 0, affinity: 0, stamp: 0, day: 0).visitDelayFactor == 1, "no affinity: normal visit delay")
        // reaction mapping
        let fin = CoupleReactionLogic.plan(.taskFinished, together: true)
        check(fin.angerDelta < 0 && fin.event == .taskFinished && fin.togetherSteps.count == 2, "finished together: calms, high-five + hug")
        let finApart = CoupleReactionLogic.plan(.taskFinished, together: false)
        check(finApart.togetherSteps.isEmpty && !finApart.herClips.isEmpty && finApart.clipDelay > 0, "finished apart: both celebrate, second a beat later")
        let err = CoupleReactionLogic.plan(.error, together: false, roll: 1)
        check(err.angerDelta > 0 && err.comfortDelay != nil && err.comfortDelay! <= 8.01 && err.comfortDelay! >= 6, "error apart: anger up, comfort visit within 8 s")
        check(CoupleReactionLogic.plan(.error, together: true).comfortDelay == nil, "error together: no comfort visit")
        check(CoupleReactionLogic.plan(.pokeHer, together: false).angerDelta < 0, "poke on her calms her")
        check(CoupleReactionLogic.plan(.pokeHim, together: false, roll: 0.1).runToHer && !CoupleReactionLogic.plan(.pokeHim, together: false, roll: 0.9).runToHer, "poke on him: sometimes runs to her")
        check(CoupleReactionLogic.plan(.manyPokesHim, together: false).jealousScene == "B8", "many pokes: jealous scene B8")
        check(CoupleReactionLogic.plan(.partnerFellAsleep, together: false, roll: 0).sleepFollowDelay! >= 4 && CoupleReactionLogic.plan(.partnerFellAsleep, together: false, roll: 1).sleepFollowDelay! <= 9.01, "partner sleeps within seconds")
        check(CoupleReactionLogic.firstExisting(["x", "y", "z"], exists: { $0 == "y" || $0 == "z" }) == "y", "first existing clip")
        var pt = PokeTracker()
        var last = 0
        for i in 0..<5 { last = pt.record(at: Double(i)) }
        check(pt.isMany(last), "5 quick pokes are many")
        check(pt.record(at: 100) == 1, "old pokes expire")
        check(CoupleSceneFrequency.off.sceneChance == 0 && CoupleSceneFrequency.often.sceneChance > CoupleSceneFrequency.sometimes.sceneChance, "scene frequency ordering")
        // the shipped catalogue itself
        var ids = Set<String>()
        for e in CoupleEpisodes.all {
            check(ids.insert(e.id).inserted, "unique scene id \(e.id)")
            check(!e.steps.isEmpty && e.weight > 0, "scene \(e.id) has steps and weight")
        }
        if failed == 0 { print("PASS couple logic tests") } else { print("FAILED \(failed)"); exit(1) }
    }
}
