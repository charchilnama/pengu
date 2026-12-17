import Foundation

nonisolated(unsafe) var failures = 0
func check(_ ok: Bool, _ msg: String) {
    if ok { print("  ok  \(msg)") } else { print("  FAIL \(msg)"); failures += 1 }
}

@main struct PersonalityTests {
    static func main() {
        let n = CouplePersonality.neutral, him = CouplePersonality.him, her = CouplePersonality.her

        // neutral = no change
        check(n.walkSpeed == 1 && n.waddle == 1 && n.stepBounce == 0 && n.blinkRate == 1 && n.voicePitch == 1 && n.headTilt == 0 && n.idleWeights.isEmpty, "neutral values")
        check(n.scaledWalkSpeed(80) == 80, "neutral walk speed unchanged")
        var allZero = true
        for i in 0..<200 {
            let c = CouplePersonality.walkCos(stepPhase: Double(i) * 0.037)
            if n.extraWaddleRoll(c: c) != 0 || n.extraStepLift(c: c) != 0 { allZero = false }
        }
        check(allZero, "neutral adds no waddle / lift")
        check(n.blinkClock == 1, "neutral blink clock 1")
        let names = ["stretch", "head-scratch", "love", "wink"]
        var same = true
        for i in 0..<100 { let r = Double(i) / 100; if n.pickIdle(roll: r, from: names) != names[min(3, Int(r * 4))] { same = false } }
        check(same, "neutral idle pick = uniform pick")

        // walk cycle phase matches PenguinPoses.walk (w = t*2pi*1.6, stepPhase = t*3.2 - 0.5)
        let t = 0.77
        check(abs(CouplePersonality.walkCos(stepPhase: t * 3.2 - 0.5) - cos(t * 2 * .pi * 1.6)) < 1e-9, "walkCos matches walk pose phase")

        // him / her differ in the intended direction
        check(her.walkSpeed > 1 && him.walkSpeed < 1 && her.walkSpeed > him.walkSpeed, "her faster, him slower")
        check(her.scaledWalkSpeed(100) > 100 && him.scaledWalkSpeed(100) < 100, "scaledWalkSpeed")
        check(him.waddle > 1 && her.waddle < 1, "him bigger waddle, her smaller")
        let c = -1.0   // peak roll
        check(abs(him.extraWaddleRoll(c: c)) > 0 && him.extraWaddleRoll(c: c) * her.extraWaddleRoll(c: c) < 0, "waddle extra opposite sign")
        check(her.extraStepLift(c: 1) > 0 && him.extraStepLift(c: 1) == 0, "her hops, he does not")
        check(her.blinkRate > 1 && him.blinkRate < 1, "her blinks more, him less")
        check(him.voicePitch < 1 && her.voicePitch > 1 && him.voicePitch < her.voicePitch, "his voice lower")
        check(him.headTilt > 0 && her.headTilt == 0, "he tilts his head")
        check((her.idleWeights["wink"] ?? 1) > (him.idleWeights["wink"] ?? 1) && (her.idleWeights["love"] ?? 1) > (him.idleWeights["love"] ?? 1), "her winks / loves more")
        check((him.idleWeights["head-scratch"] ?? 1) > (her.idleWeights["head-scratch"] ?? 1) && (him.idleWeights["tired"] ?? 1) > (her.idleWeights["tired"] ?? 1), "him scratches / tired more")

        // ranges sane (subtle differences)
        for (nm, p) in [("him", him), ("her", her)] {
            check((0.8...1.2).contains(p.walkSpeed) && (0.7...1.4).contains(p.waddle) && (0...0.6).contains(p.stepBounce)
                  && (0.7...1.5).contains(p.blinkRate) && (0.75...1.3).contains(p.voicePitch) && (0...0.15).contains(p.headTilt), "\(nm) ranges subtle")
            check(p.idleWeights.values.allSatisfy { $0 > 0 && $0 < 5 }, "\(nm) idle weights sane")
        }

        // weighted pick: frequencies follow weights, every name still possible
        let extra = names + ["tired"]
        for (nm, p, fav) in [("her", her, "wink"), ("him", him, "head-scratch")] {
            var counts: [String: Int] = [:]
            for i in 0..<10_000 { counts[p.pickIdle(roll: (Double(i) + 0.5) / 10_000, from: extra)!, default: 0] += 1 }
            check(counts[fav]! == counts.values.max()!, "\(nm) favours \(fav)")
            check(extra.allSatisfy { counts[$0, default: 0] > 0 }, "\(nm) every clip still possible")
        }
        check(her.pickIdle(roll: 5, from: names) != nil && her.pickIdle(roll: -1, from: names) != nil && her.pickIdle(roll: 0.5, from: []) == nil, "pick edge cases")
        var bad = CouplePersonality(); bad.walkSpeed = .nan; bad.waddle = .infinity; bad.blinkRate = 0
        check(bad.scaledWalkSpeed(10).isFinite && bad.extraWaddleRoll(c: 0.5).isFinite && bad.blinkClock >= 0.3, "garbage values stay finite")

        // voice pitch: neutral identical, lower = longer, higher = shorter, finite and bounded
        for id in [SoundID.chirp, .pop] {
            let base = SoundSynth.samples(for: id)
            check(SoundSynth.samples(for: id, pitch: 1) == base, "\(id) pitch 1 unchanged")
            let hi = SoundSynth.samples(for: id, pitch: her.voicePitch), lo = SoundSynth.samples(for: id, pitch: him.voicePitch)
            check(hi.count < base.count && lo.count > base.count, "\(id) her shorter / him longer")
            check((hi + lo).allSatisfy { $0.isFinite && abs($0) <= SoundSynth.peakLevel + 0.001 }, "\(id) pitched samples finite and bounded")
            check(hi.last == 0 && lo.last == 0, "\(id) silent edge")
        }

        // names
        let d = UserDefaults(suiteName: "pengu.personality.test")!
        d.removePersistentDomain(forName: "pengu.personality.test")
        check(CoupleNames.him(d) == "Him" && CoupleNames.her(d) == "Her", "default names")
        CoupleNames.setHim("  Bobo \n", d); CoupleNames.setHer("Mimi", d)
        check(CoupleNames.him(d) == "Bobo" && CoupleNames.her(d) == "Mimi", "set names trimmed")
        CoupleNames.setHim("   ", d)
        check(CoupleNames.him(d) == "Him", "blank name falls back")
        d.set(String(repeating: "x", count: 99), forKey: CoupleNames.keyHer)
        check(CoupleNames.her(d).count == CoupleNames.maxLength, "long name capped")
        check(CoupleNames.keyHim == "pengu.couple.nameHim" && CoupleNames.keyHer == "pengu.couple.nameHer", "keys")
        d.removePersistentDomain(forName: "pengu.personality.test")

        if failures == 0 { print("PASS") } else { print("\(failures) FAILURES"); exit(1) }
    }
}
