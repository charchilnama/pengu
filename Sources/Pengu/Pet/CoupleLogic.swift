import CoreGraphics
import Foundation

// Couple mode (pure rules, no AppKit): roles, how often a visit happens, where the visitor stands next to the host,
// what the two do together (the script) and the shared walk. The state machine that drives the two pets lives in
// CoupleDirector.swift. Tests: Tests/test-couple-logic.sh.

enum CoupleRole: String, Sendable {
    case him, her
    var other: CoupleRole { self == .him ? .her : .him }
}

enum CoupleFrequency: String, CaseIterable, Sendable {
    case rare, normal, often
    var title: String { rawValue.capitalized }
    /// Seconds between the end of one visit and the start of the next (a random value in this range).
    var delayRange: ClosedRange<Double> {
        switch self {
        case .rare: return 360...900
        case .normal: return 90...240
        case .often: return 40...100
        }
    }
}

/// One step of what the couple does together once they stand side by side.
enum CoupleAct: Equatable, Sendable {
    /// A reaction clip played by both (the pet on the right plays the mirrored "-l" version).
    case clip(String, seconds: Double)
    /// Both walk the same way at the same speed for about `distance` points (design pt, scaled by the controller).
    case walkTogether(distance: CGFloat)
}

enum CoupleLogic {
    static let meetClip = "couple-meet"
    static let nuzzleClip = "couple-nuzzle"
    static let holdClip = "couple-hold"
    static let waveClip = "couple-wave"

    /// Seconds until the next visit.
    static func nextVisitDelay(_ f: CoupleFrequency, roll: Double) -> Double {
        let r = f.delayRange
        return r.lowerBound + min(1, max(0, roll)) * (r.upperBound - r.lowerBound)
    }

    /// Distance between the two window origins when they stand side by side (bodies nearly touch).
    static func sideGap(panelWidth: CGFloat) -> CGFloat { panelWidth * 0.36 }

    /// Where the visitor stands next to the host. Prefers `preferRight`; falls back to the other side when the host is
    /// too close to the edge of its walk range. `visitorOnRight` = the visitor ends up on the host's right.
    static func meetSpot(hostX: CGFloat, range: ClosedRange<CGFloat>, gap: CGFloat, preferRight: Bool)
        -> (x: CGFloat, visitorOnRight: Bool) {
        let rightX = hostX + gap, leftX = hostX - gap
        let rightFits = rightX <= range.upperBound, leftFits = leftX >= range.lowerBound
        let onRight = preferRight ? (rightFits || !leftFits) : !(leftFits || !rightFits)
        let x = onRight ? rightX : leftX
        return (min(max(x, range.lowerBound), range.upperBound), onRight)
    }

    /// The script of one visit: meet, one or two cuddles, maybe a stroll together, wave goodbye.
    static func script(rolls: [Double]) -> [CoupleAct] {
        func r(_ i: Int) -> Double { i < rolls.count ? min(0.999, max(0, rolls[i])) : 0.5 }
        var s: [CoupleAct] = [.clip(meetClip, seconds: 2.6)]
        let cuddles: [CoupleAct] = [.clip(nuzzleClip, seconds: 3.8), .clip(holdClip, seconds: 4.2)]
        let first = Int(r(0) * 2)
        s.append(cuddles[first])
        if r(1) < 0.5 { s.append(cuddles[1 - first]) }
        if r(2) < 0.6 { s.append(.walkTogether(distance: 160 + 140 * CGFloat(r(3)))) }
        s.append(.clip(waveClip, seconds: 2.4))
        return s
    }

    /// Shared walk: both move `distance` the same way (toward the side with more room), staying `gap` apart. Returns
    /// each pet's target x and the direction (+1 right). Clamped so both stay inside `range`.
    static func walkTargets(leftX: CGFloat, rightX: CGFloat, range: ClosedRange<CGFloat>, distance: CGFloat)
        -> (left: CGFloat, right: CGFloat, direction: CGFloat) {
        let roomRight = range.upperBound - rightX, roomLeft = leftX - range.lowerBound
        let dir: CGFloat = roomRight >= roomLeft ? 1 : -1
        let room = max(0, dir > 0 ? roomRight : roomLeft)
        let d = min(distance, room) * dir
        return (leftX + d, rightX + d, dir)
    }

    /// Clip name for the pet whose partner stands on its right (`partnerOnRight`) or left.
    static func clipName(_ base: String, partnerOnRight: Bool) -> String { partnerOnRight ? base : base + "-l" }
}


// MARK: Settings enums (scene frequency, visit length)

/// How often a visit includes a story scene instead of a plain cuddle.
enum CoupleSceneFrequency: String, CaseIterable, Sendable {
    case off, sometimes, often
    var title: String { rawValue.capitalized }
    /// Chance that one visit slot is a story scene (otherwise a plain cuddle / stroll).
    var sceneChance: Double {
        switch self {
        case .off: return 0
        case .sometimes: return 0.45
        case .often: return 0.9
        }
    }
}

/// How long a visit lasts: the number of slots between greeting and goodbye.
enum CoupleVisitLength: String, CaseIterable, Sendable {
    case short, normal, long
    var title: String { rawValue.capitalized }
    var slots: ClosedRange<Int> {
        switch self {
        case .short: return 1...1
        case .normal: return 1...2
        case .long: return 2...3
        }
    }
}

enum CoupleSlot: Equatable, Sendable { case scene, classic }

// MARK: Mood and affinity

enum CoupleEvent: Sendable {
    case visit, hug, poke, taskFinished
    var affinityGain: Double {
        switch self {
        case .visit: return 0.03
        case .hug: return 0.02
        case .poke: return 0.01
        case .taskFinished: return 0.04
        }
    }
}

/// Her anger (0 calm ... 1 furious, always cools down within `angerSecondsToCalm`) and the couple's affinity (0...1, falls
/// a little each day, makes visits more frequent and hearts more likely). Pure: times are passed in (epoch seconds).
struct CoupleMood: Equatable, Sendable {
    var anger = 0.0
    var affinity = 0.3
    var stamp = 0.0
    /// Day number (epoch days) of the last affinity decay.
    var day = 0

    /// Seconds a fully furious she needs to calm down by herself (so she is never angry for more than this).
    static let angerSecondsToCalm = 200.0
    static let affinityDailyKeep = 0.92

    static func clamp01(_ x: Double) -> Double { min(1, max(0, x)) }

    /// Applies the passage of time: anger cools down linearly, affinity decays once per day.
    mutating func advance(to now: Double) {
        if stamp <= 0 { stamp = now; day = Int(now / 86400); return }
        let dt = max(0, now - stamp)
        stamp = now
        anger = Self.clamp01(anger - dt / Self.angerSecondsToCalm)
        let today = Int(now / 86400)
        let days = min(60, max(0, today - day))
        if days > 0 { affinity = Self.clamp01(affinity * pow(Self.affinityDailyKeep, Double(days))) }
        day = max(day, today)
    }
    mutating func bumpAnger(_ delta: Double) { anger = Self.clamp01(anger + delta) }
    mutating func add(_ e: CoupleEvent) { affinity = Self.clamp01(affinity + e.affinityGain) }
    /// After an abort (drag, sleep, card, screen change ...): she is never left furious.
    mutating func calmAfterAbort() { anger = min(anger, 0.35) }

    /// Multiplier on the delay between visits: 1 with no affinity, 0.6 with full affinity.
    var visitDelayFactor: Double { 1 - 0.4 * affinity }
    /// Chance of an extra heart in the couple clips (0.2 ... 0.8).
    var heartChance: Double { 0.2 + 0.6 * affinity }
}

// MARK: Scene selection

extension CoupleLogic {
    /// Number of slots in this visit and what each is (a story scene or a plain cuddle). `rolls[0]` = length, then one per slot.
    static func planSlots(frequency: CoupleSceneFrequency, length: CoupleVisitLength, rolls: [Double]) -> [CoupleSlot] {
        func r(_ i: Int) -> Double { i < rolls.count ? min(0.999, max(0, rolls[i])) : 0.5 }
        let lo = length.slots.lowerBound, hi = length.slots.upperBound
        let n = lo + Int(r(0) * Double(hi - lo + 1))
        return (0..<n).map { r($0 + 1) < frequency.sceneChance ? .scene : .classic }
    }

    /// A plain cuddle / stroll slot (the round 1 visit contents) expressed as steps.
    static func classicSteps(roll: Double, roll2: Double = 0.5) -> [CoupleStepKind] {
        let r = min(0.999, max(0, roll)), r2 = min(1, max(0, roll2))
        if r < 0.4 { return [.play(base: nuzzleClip, seconds: 3.8)] }
        if r < 0.8 { return [.play(base: holdClip, seconds: 4.2)] }
        return [.walkTogether(distance: 160 + 140 * CGFloat(r2))]
    }

    /// Weights of the scene families for the next scene.
    static func familyWeights(anger: Double, after last: CoupleSceneKind?, hour: Int? = nil) -> [(CoupleSceneKind, Double)] {
        if last == .fight { return [(.makeUp, 100), (.cozy, 1)] }
        var cozy = anger < 0.3 ? 2.5 : 0.3
        if let h = hour, h >= 18 || h < 5 { cozy *= 1.5 }
        return [(.fun, 3), (.tease, 2),
                (.fight, anger >= 0.45 ? 3 : 0),
                (.makeUp, anger > 0.2 ? 4 : 0),
                (.cozy, cozy)]
    }

    /// Scenes that may be picked right now (random picks never include greetings or reaction-only scenes).
    static func eligible(_ all: [CoupleEpisode], kind: CoupleSceneKind? = nil, anger: Double, hammerOn: Bool,
                         lastID: String?, ignoreAnger: Bool = false) -> [CoupleEpisode] {
        all.filter { e in
            e.kind != .greeting && e.kind != .reaction && (kind == nil || e.kind == kind!)
                && (ignoreAnger || e.angerRange.contains(anger))
                && (hammerOn || !e.usesHammer) && e.id != lastID && e.weight > 0
        }
    }

    static func weightedPick<T>(_ items: [(T, Double)], roll: Double) -> T? {
        let total = items.reduce(0) { $0 + max(0, $1.1) }
        guard total > 0 else { return nil }
        var t = min(0.999999, max(0, roll)) * total
        for (v, w) in items where w > 0 {
            if t < w { return v }
            t -= w
        }
        return items.last { $0.1 > 0 }?.0
    }

    /// Picks the next story scene: a family by weight, then a scene of that family by weight. No repeat of `lastID`,
    /// respects the anger range and the hammer toggle. `forceKind` limits it to one family (make-ups after a fight).
    static func pickEpisode(_ all: [CoupleEpisode], anger: Double, hammerOn: Bool, lastID: String?, lastKind: CoupleSceneKind?,
                            forceKind: CoupleSceneKind? = nil, ignoreAnger: Bool = false, hour: Int? = nil,
                            familyRoll: Double, sceneRoll: Double) -> CoupleEpisode? {
        let pool = eligible(all, kind: forceKind, anger: anger, hammerOn: hammerOn, lastID: lastID, ignoreAnger: ignoreAnger)
        guard !pool.isEmpty else { return nil }
        let kinds = forceKind.map { [($0, 1.0)] } ?? familyWeights(anger: anger, after: lastKind, hour: hour)
        let present = kinds.filter { k in pool.contains { $0.kind == k.0 } }
        let kind = weightedPick(present, roll: familyRoll) ?? pool[0].kind
        let inKind = pool.filter { $0.kind == kind }
        return weightedPick(inKind.map { ($0, $0.weight) }, roll: sceneRoll) ?? inKind.first
    }

    /// A greeting scene (kind `.greeting`) by weight; nil when none exists (the plain meet clip is used).
    static func pickGreeting(_ all: [CoupleEpisode], roll: Double) -> CoupleEpisode? {
        let g = all.filter { $0.kind == .greeting && $0.weight > 0 }
        return weightedPick(g.map { ($0, $0.weight) }, roll: roll)
    }

    /// Clip a pet plays for `base`: "<base>-<role>" when it exists, else "<base>", else nil (nothing to play).
    static func resolveClip(_ base: String, role: CoupleRole, exists: (String) -> Bool) -> String? {
        let asym = base + "-" + role.rawValue
        if exists(asym) { return asym }
        return exists(base) ? base : nil
    }

    /// A scene is valid when every `.play` base resolves for both roles and each resolved clip has its "-l" twin.
    static func clipGaps(_ steps: [CoupleStepKind], exists: (String) -> Bool) -> [String] {
        var gaps: [String] = []
        for step in steps {
            let base: String
            switch step { case .play(let b, _): base = b; case .playAt(let b, _, _): base = b; default: continue }
            for role in [CoupleRole.him, .her] {
                guard let n = resolveClip(base, role: role, exists: exists) else { gaps.append("\(base): no clip for \(role.rawValue)"); continue }
                if !exists(n + "-l") { gaps.append("\(n): missing mirrored twin \(n)-l") }
            }
        }
        return Array(Set(gaps)).sorted()
    }
}

// MARK: Reactions to the user

enum CoupleTrigger: Equatable, Sendable {
    case taskFinished, error, needsYou, userReturned, pokeHer, pokeHim, manyPokesHim, partnerFellAsleep
}

/// What the couple does extra for one trigger (the normal single-pet reaction stays). Clip lists are candidates: the first
/// that exists is played, none = nothing.
struct CoupleReactionPlan: Equatable, Sendable {
    var angerDelta = 0.0
    var event: CoupleEvent?
    /// The partner makes a comfort visit within `comfortDelay` seconds.
    var comfortDelay: Double?
    /// Steps inserted into a visit that is already running (both on one screen).
    var togetherSteps: [CoupleStepKind] = []
    var himClips: [String] = []
    var herClips: [String] = []
    /// Delay before the clips (the second pet reacts a beat later).
    var clipDelay = 0.0
    /// He runs over to her (short visit).
    var runToHer = false
    var jealousScene: String?
    /// The partner yawns and falls asleep after this many seconds.
    var sleepFollowDelay: Double?
}

enum CoupleReactionLogic {
    static func plan(_ t: CoupleTrigger, together: Bool, roll: Double = 0.5) -> CoupleReactionPlan {
        var p = CoupleReactionPlan()
        switch t {
        case .taskFinished:
            p.angerDelta = -0.2
            p.event = .taskFinished
            if together { p.togetherSteps = [.play(base: "couple-highfive", seconds: 2.2), .play(base: "couple-hug", seconds: 3.4)] }
            else { p.herClips = ["couple-highfive-her", "celebrate"]; p.himClips = ["celebrate"]; p.clipDelay = 0.5 }
        case .error:
            p.angerDelta = 0.35
            if together { p.togetherSteps = [.play(base: "couple-blame", seconds: 2.4), .play(base: "couple-hug", seconds: 3.0)] }
            else { p.himClips = ["couple-worried", "surprised"]; p.herClips = ["couple-blame"]; p.comfortDelay = 6 + 2 * min(1, max(0, roll)) }
        case .needsYou:
            p.clipDelay = 0.6
        case .userReturned:
            p.himClips = ["couple-wave-him", "wave", "wink"]; p.herClips = ["wink", "love"]; p.clipDelay = 0.4
        case .pokeHer:
            p.angerDelta = -0.25
            p.event = .poke
            p.himClips = ["wave", "wink"]; p.clipDelay = 0.5
        case .pokeHim:
            p.event = .poke
            p.runToHer = roll < 0.5
        case .manyPokesHim:
            p.angerDelta = 0.2
            p.jealousScene = "B8"
        case .partnerFellAsleep:
            p.himClips = ["tired"]; p.herClips = ["tired"]
            p.sleepFollowDelay = 4 + 5 * min(1, max(0, roll))
        }
        return p
    }

    static func firstExisting(_ names: [String], exists: (String) -> Bool) -> String? { names.first(where: exists) }
}

/// Counts recent pokes on one pet (many pokes on him make her jealous).
struct PokeTracker: Sendable {
    private(set) var times: [Double] = []
    static let window = 20.0
    static let manyThreshold = 5
    /// Records a poke and returns how many happened inside the window.
    mutating func record(at now: Double) -> Int {
        times.append(now)
        times.removeAll { now - $0 > Self.window }
        return times.count
    }
    mutating func reset() { times = [] }
    func isMany(_ count: Int) -> Bool { count >= Self.manyThreshold }
}
