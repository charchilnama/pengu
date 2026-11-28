import Foundation

// Automatic reactions: which clip (if any) Pengu plays for an agent / app moment.
// Pure logic (Foundation only): triggers + time + a snapshot of the pet's state in, an optional clip out.
// The brain owns one `ReactionPolicy`, feeds it triggers (`submit`) and asks it every frame (`tick`).
// Tests: Tests/test-reaction-policy.sh.

/// What kind of tool an agent started (only edits and shell runs make Pengu type).
enum ToolKind: Equatable, Sendable { case edit, run, other }

/// An agent / app moment that may deserve a reaction.
enum ReactionTrigger: Equatable, Sendable {
    /// The user sent a prompt: the agent starts working (anchor for the "long gap -> thinking" rule).
    case turnStarted
    /// The agent started a tool.
    case toolStarted(ToolKind)
    /// A permission or question is waiting for the user.
    case needsYou
    /// A turn finished successfully; `duration` in seconds (nil = unknown, treated as short).
    case taskFinished(duration: Double?)
    /// One tool call failed (not an interrupt).
    case toolFailed
    /// The whole turn failed.
    case taskFailed
    /// The user denied a permission.
    case denied
    /// First interaction after `absence` seconds without one (`fromSleep`: the pet just woke up).
    case returned(absence: Double, fromSleep: Bool)
}

extension Notification.Name {
    /// Posted by the router / store with userInfo["trigger"] = a `ReactionTrigger`; PetController hands it to the brain.
    static let penguReactionTrigger = Notification.Name("pengu.reactionTrigger")
}

extension ReactionTrigger {
    /// Broadcasts this trigger (main thread in practice; the observer re-enters the main actor).
    func post() {
        NotificationCenter.default.post(name: .penguReactionTrigger, object: nil, userInfo: ["trigger": self])
    }
}

/// A snapshot of the pet's state when the policy is asked (all plain values).
struct ReactionContext: Equatable, Sendable {
    /// An agent session is working (tool use ongoing / thinking).
    var busy = false
    /// A permission / question card is waiting for the user.
    var cardWaiting = false
    var dragging = false
    /// In the air (thrown, falling, hopping).
    var flying = false
    var sleeping = false
    var walking = false
    /// A fall / drag / throw scene owns the pet.
    var scenePlaying = false
    /// Any clip or built-in reaction (poke shake, dizzy, yawn) is playing right now.
    var reactionPlaying = false
    /// Priority of what is playing: `ReactionPolicy.foreignPriority` for clips the policy did not start
    /// (menu previews, chat, built-in reactions), so they are never interrupted.
    var playingPriority = 0
    var reduceMotion = false
    /// Panel setting "React to agent activity".
    var reactToAgents = true
    /// Panel setting "Idle reactions" is not Off.
    var idleReactions = true
    /// Pet is calm and standing, agent quiet, card closed (what the idle scheduler also requires).
    var idleCalm = false
    /// Local hour 0...23.
    var hour = 12
    /// A random number 0..<1 (injected so the policy stays pure and testable).
    var roll = 0.5
}

/// A clip to play now.
struct ReactionPlay: Equatable, Sendable {
    let clip: String
    let priority: Int
}

struct ReactionPolicy {
    // MARK: tuning
    enum Tuning {
        /// Minimum seconds between two automatic clips (attention is exempt).
        static let globalGap = 6.0
        /// Seconds without a tool before the pet looks like it is thinking.
        static let thinkingGap = 12.0
        /// A silent agent for longer than this is probably stuck or gone: no more busy loops.
        static let busyStale = 600.0
        /// Turn length (s): shorter = no reaction, below `longTask` = small love / wink, from `longTask` = celebrate.
        static let minTask = 10.0, longTask = 150.0
        /// Failures within this window count as "repeated" (shiver instead of surprised) from `repeatedFailures`.
        static let failureWindow = 120.0
        static let repeatedFailures = 3
        /// Absence that makes the next interaction a "welcome back".
        static let longAbsence = 30.0 * 60
        /// Late night = local hour >= 23 or < 5; checked at most every `lateCheckEvery` s, then only with this chance.
        static let lateStart = 23, lateEnd = 5
        static let lateCheckEvery = 600.0, lateChance = 0.35
        /// How long the waiting card keeps asking for attention again.
        static let waitingRepeat = 45.0
        /// The waiting clip starts after the brain's own alert look (`PenguinBrain.K.alertLook`).
        static let waitingDelay = 1.3
    }

    /// Priorities: attention > finish / failure > busy loops > ambient / idle.
    static let attentionPriority = 4, finishPriority = 3, busyPriority = 2, ambientPriority = 1
    static let foreignPriority = 99

    /// Seconds before the same clip may be started again by the policy.
    static let cooldowns: [String: Double] = [
        "waiting": 40, "celebrate": 20, "love": 60, "wink": 60, "surprised": 25, "shiver": 60,
        "typing": 25, "thinking": 45, "tired": 20 * 60, "stretch": 10 * 60,
    ]

    private struct Pending {
        let trigger: ReactionTrigger
        let notBefore: Double
        let expires: Double
    }

    private var pending: [Pending] = []
    private(set) var lastPlayed: [String: Double] = [:]
    private(set) var lastAny = -Double.infinity
    /// Last tool / prompt time (anchor for the thinking gap); nil = nothing yet.
    private(set) var lastActivity: Double?
    private var failures: [Double] = []
    private var nextLateCheck = -Double.infinity
    private var nextWaitingRepeat = -Double.infinity

    init() {}

    // MARK: input

    /// Records a trigger. Cheap and safe to call from anywhere; the clip is chosen later by `tick`.
    mutating func submit(_ trigger: ReactionTrigger, now: Double) {
        switch trigger {
        case .turnStarted:
            lastActivity = now
        case .toolStarted(let kind):
            lastActivity = now
            if kind != .other { pending.append(Pending(trigger: trigger, notBefore: now, expires: now + 4)) }
        case .needsYou:
            nextWaitingRepeat = now + Tuning.waitingRepeat
            pending.append(Pending(trigger: trigger, notBefore: now + Tuning.waitingDelay, expires: now + 12))
        case .taskFinished:
            pending.append(Pending(trigger: trigger, notBefore: now + 0.4, expires: now + 15))
        case .toolFailed:
            noteFailure(now)
            pending.append(Pending(trigger: trigger, notBefore: now, expires: now + 4))
        case .taskFailed, .denied:
            noteFailure(now)
            pending.append(Pending(trigger: trigger, notBefore: now, expires: now + 15))
        case .returned:
            pending.append(Pending(trigger: trigger, notBefore: now + 0.5, expires: now + 8))
        }
    }

    /// The brain started a clip that the policy did not choose (idle scheduler): counts for the global gap.
    mutating func notePlayed(_ clip: String, now: Double) {
        lastPlayed[clip] = now
        lastAny = now
    }

    /// True when an idle (random) clip may start: respects the global gap.
    func globalGapOK(now: Double) -> Bool { now - lastAny >= Tuning.globalGap }

    // MARK: decision

    /// Call every frame (cheap). Returns the clip to start now, or nil.
    mutating func tick(now: Double, ctx: ReactionContext) -> ReactionPlay? {
        pending.removeAll { $0.expires <= now }
        failures.removeAll { now - $0 > Tuning.failureWindow }

        // Hard blocks: never interrupt a scene, a drag, a flight or sleep. Triggers wait (they expire).
        if ctx.scenePlaying || ctx.dragging || ctx.flying || ctx.sleeping { return nil }

        // Pending triggers, highest priority first, oldest first.
        let ordered = pending.enumerated().sorted { a, b in
            let pa = Self.priority(of: a.element.trigger), pb = Self.priority(of: b.element.trigger)
            return pa != pb ? pa > pb : a.offset < b.offset
        }
        var drop = Set<Int>()
        var chosen: ReactionPlay?
        for entry in ordered {
            let index = entry.offset, item = entry.element
            if item.notBefore > now { continue }
            guard let want = resolve(item.trigger, now: now, ctx: ctx) else { drop.insert(index); continue }
            if !Self.cooledDown(want.clip, now: now, last: lastPlayed) { drop.insert(index); continue }
            // Something is playing: only a higher priority may cut it, and busy loops never cut anything. Else keep waiting (it may expire).
            if ctx.reactionPlaying && (want.priority <= ctx.playingPriority || want.priority <= Self.busyPriority) { continue }
            if want.priority < Self.attentionPriority && now - lastAny < Tuning.globalGap { continue }
            if want.priority <= Self.busyPriority && ctx.walking { continue }
            chosen = want
            drop.insert(index)
            break
        }
        if !drop.isEmpty {
            pending = pending.enumerated().filter { !drop.contains($0.offset) }.map(\.element)
        }
        if let chosen { return start(chosen, now: now) }

        // Rules driven by state rather than by a trigger.
        guard !ctx.reactionPlaying else { return nil }
        let gapOK = globalGapOK(now: now)

        // The card has been waiting for a long time: a gentle reminder.
        if ctx.cardWaiting && ctx.reactToAgents, now >= nextWaitingRepeat {
            nextWaitingRepeat = now + Tuning.waitingRepeat
            if Self.cooledDown("waiting", now: now, last: lastPlayed) { return start(ReactionPlay(clip: "waiting", priority: Self.attentionPriority), now: now) }
        }
        // Busy but the agent has been quiet for a while: thinking.
        if ctx.busy && ctx.reactToAgents && !ctx.reduceMotion && !ctx.walking && gapOK, let a = lastActivity,
           now - a >= Tuning.thinkingGap, now - a < Tuning.busyStale, Self.cooledDown("thinking", now: now, last: lastPlayed) {
            return start(ReactionPlay(clip: "thinking", priority: Self.busyPriority), now: now)
        }
        // Late night, nothing going on: now and then a tired look.
        if ctx.idleCalm && ctx.idleReactions && !ctx.reduceMotion && !ctx.busy && !ctx.cardWaiting && gapOK,
           Self.isLateNight(hour: ctx.hour), now >= nextLateCheck {
            nextLateCheck = now + Tuning.lateCheckEvery
            if ctx.roll < Tuning.lateChance, Self.cooledDown("tired", now: now, last: lastPlayed) {
                return start(ReactionPlay(clip: "tired", priority: Self.ambientPriority), now: now)
            }
        }
        return nil
    }

    /// True when a busy loop (typing / thinking) is playing but the agent stopped being busy: the brain stops it.
    static func shouldStopBusyLoop(playing clip: String?, ctx: ReactionContext) -> Bool {
        guard let clip, clip == "typing" || clip == "thinking" else { return false }
        return !ctx.busy
    }

    // MARK: helpers

    private mutating func start(_ p: ReactionPlay, now: Double) -> ReactionPlay {
        lastPlayed[p.clip] = now
        lastAny = now
        return p
    }

    private mutating func noteFailure(_ now: Double) { failures.append(now) }

    static func priority(of t: ReactionTrigger) -> Int {
        switch t {
        case .needsYou: attentionPriority
        case .taskFinished, .taskFailed, .denied, .toolFailed: finishPriority
        case .toolStarted: busyPriority
        case .turnStarted, .returned: ambientPriority
        }
    }

    static func cooledDown(_ clip: String, now: Double, last: [String: Double]) -> Bool {
        guard let t = last[clip] else { return true }
        return now - t >= (cooldowns[clip] ?? 0)
    }

    static func isLateNight(hour: Int) -> Bool { hour >= Tuning.lateStart || hour < Tuning.lateEnd }

    /// Which clip a trigger wants right now (nil = drop the trigger: gated off, or not worth a reaction).
    private func resolve(_ t: ReactionTrigger, now: Double, ctx: ReactionContext) -> ReactionPlay? {
        let agents = ctx.reactToAgents
        switch t {
        case .turnStarted:
            return nil
        case .toolStarted:
            guard agents, !ctx.reduceMotion, ctx.busy else { return nil }
            return ReactionPlay(clip: "typing", priority: Self.busyPriority)
        case .needsYou:
            // A functional alert: stays on with Reduce motion (the clip is small), off with the agent toggle.
            guard agents, ctx.cardWaiting else { return nil }
            return ReactionPlay(clip: "waiting", priority: Self.attentionPriority)
        case .taskFinished(let d):
            guard agents, !ctx.reduceMotion, let d, d >= Tuning.minTask else { return nil }
            if d >= Tuning.longTask { return ReactionPlay(clip: "celebrate", priority: Self.finishPriority) }
            // Small thanks: whichever of love / wink was played less recently.
            let love = lastPlayed["love"] ?? -.infinity, wink = lastPlayed["wink"] ?? -.infinity
            let pick = love <= wink ? "love" : "wink"
            return ReactionPlay(clip: pick, priority: Self.finishPriority)
        case .toolFailed, .taskFailed, .denied:
            guard agents, !ctx.reduceMotion else { return nil }
            let repeated = failures.count >= Tuning.repeatedFailures
            return ReactionPlay(clip: repeated ? "shiver" : "surprised", priority: Self.finishPriority)
        case .returned(let absence, let fromSleep):
            guard ctx.idleReactions, !ctx.reduceMotion, absence >= Tuning.longAbsence else { return nil }
            return ReactionPlay(clip: fromSleep ? "stretch" : "wink", priority: Self.ambientPriority)
        }
    }
}
