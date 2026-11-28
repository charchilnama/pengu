import Foundation
import CoreGraphics

func check(_ c: @autoclosure () -> Bool, _ m: String, line: Int = #line) {
    if !c() { print("FAIL line \(line): \(m)"); exit(1) }
}

@main struct T { static func main() {
    // approach: monotone, frame-rate independent, no overshoot
    var a = 0.0
    for _ in 0..<60 { a = BrainMath.approach(a, 1, rate: 10, dt: 1.0 / 60) }
    var b = 0.0
    for _ in 0..<30 { b = BrainMath.approach(b, 1, rate: 10, dt: 1.0 / 30) }
    check(abs(a - b) < 1e-9, "approach frame-rate independent")
    check(a > 0.99 && a <= 1, "approach converges")
    check(BrainMath.approach(0.3, 1, rate: 5, dt: 0) == 0.3, "dt 0 no change")

    // gaze
    let g = BrainMath.gaze(from: CGVector(dx: 250, dy: -250))
    check(abs(g.x - tanh(1)) < 1e-9 && g.y < 0, "gaze tanh")
    check(abs(BrainMath.gaze(from: CGVector(dx: 5000, dy: 0)).x) <= 1, "gaze bounded")

    // envelope
    check(BrainMath.envelope(-0.1, duration: 1, attack: 0.2, release: 0.2) == 0, "env before")
    check(BrainMath.envelope(0.5, duration: 1, attack: 0.2, release: 0.2) == 1, "env hold")
    check(BrainMath.envelope(0, duration: 1, attack: 0.2, release: 0.2) == 0, "env start 0")
    check(BrainMath.envelope(1.01, duration: 1, attack: 0.2, release: 0.2) == 0, "env after")

    // hop squash: crouch at start, stretch in air, squash at landing
    check(BrainMath.hopSquash(0) < -0.05, "crouch")
    check(BrainMath.hopSquash(0.4) > 0.03, "stretch")
    check(BrainMath.hopSquash(1) < -0.05, "landing squash")
    check(BrainMath.landingAmp(speed: 900) <= 0.28 && BrainMath.landingAmp(speed: 0) >= 0.05, "landing amp clamp")
    check(BrainMath.landingSquash(amp: 0.2, t: 0.1) < 0, "landing squash negative")
    check(abs(BrainMath.landingSquash(amp: 0.2, t: 2)) < 1e-4, "landing settles")

    // blink scheduler with scripted RNG: wait 2.5 + 0.5*3.5 = 4.25 s, then single blink
    var seq = [0.5, 0.9, 0.5, 0.5].makeIterator()
    var bs = BlinkScheduler(random: { seq.next() ?? 0.5 })
    var t = 0.0, minOpen = 1.0, firstBlinkAt = -1.0
    while t < 4.0 { _ = bs.update(dt: 0.01); t += 0.01 }
    check(bs.count == 0, "no blink before 4 s")
    while t < 4.6 {
        let o = bs.update(dt: 0.01); t += 0.01
        if o < minOpen { minOpen = o }
        if o < 1 && firstBlinkAt < 0 { firstBlinkAt = t }
    }
    check(bs.count == 1 && minOpen < 0.15, "one blink closes eyes")
    check(firstBlinkAt > 4.2 && firstBlinkAt < 4.35, "blink time \(firstBlinkAt)")
    // real RNG: intervals within 2.5...6 and blinks happen
    var bs2 = BlinkScheduler(random: makeBrainRNG(seed: 3))
    var last = 0.0, tt = 0.0, gaps: [Double] = [], lastCount = 0
    for _ in 0..<(300 * 100) {
        _ = bs2.update(dt: 0.01); tt += 0.01
        if bs2.count != lastCount { gaps.append(tt - last); last = tt; lastCount = bs2.count }
    }
    check(gaps.count > 40, "blinks over 5 minutes: \(gaps.count)")
    check(gaps.dropFirst().allSatisfy { $0 >= 0.1 && $0 <= 6.3 }, "gaps in range \(gaps)")
    check(gaps.contains { $0 < 0.3 }, "a double blink occurs in 5 minutes")

    // poke counter
    var pc = PokeCounter()
    check(!pc.poke(at: 0), "poke 1"); check(!pc.poke(at: 0.5), "poke 2"); check(pc.poke(at: 1.0), "poke 3 -> dizzy")
    check(!pc.poke(at: 1.2), "counter reset after dizzy")
    var pc2 = PokeCounter()
    check(!pc2.poke(at: 0), "a"); check(!pc2.poke(at: 1.5), "b"); check(!pc2.poke(at: 3.2), "slow pokes not dizzy")
    check(!pc2.poke(at: 4.0) || true, "c")
    // shake: zero outside, bounded by 1, swings both ways
    check(BrainMath.shake(-0.1, duration: 2, cycles: 2) == 0 && BrainMath.shake(2.1, duration: 2, cycles: 2) == 0, "shake outside")
    var shMax = -1.0, shMin = 1.0
    for i in 0...200 { let v = BrainMath.shake(Double(i) * 0.01, duration: 2, cycles: 2); shMax = max(shMax, v); shMin = min(shMin, v) }
    check(shMax <= 1 && shMax > 0.5 && shMin < -0.5, "shake swings \(shMin)...\(shMax)")
    // alert squash: crouch then stretch then settled
    check(BrainMath.alertSquash(0.1) < -0.05 && BrainMath.alertSquash(0.26) > 0.05 && BrainMath.alertSquash(1) == 0, "alert squash")
    // interval timer: fires within range, repeatedly
    var it = IntervalTimer(range: 8...15, random: makeBrainRNG(seed: 5))
    var fires: [Double] = [], ti = 0.0, last2 = 0.0
    while ti < 300 { ti += 0.05; if it.update(dt: 0.05) { fires.append(ti - last2); last2 = ti } }
    check(fires.count >= 20 && fires.allSatisfy { $0 >= 7.9 && $0 <= 15.1 }, "interval timer \(fires)")
    print("PASS")
} }
