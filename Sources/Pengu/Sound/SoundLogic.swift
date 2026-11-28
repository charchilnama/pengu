import Foundation

// Pure logic for Pengu's sound effects: which sound a moment maps to, per-sound cooldowns, and every gating rule
// (master switch, category switches, volume, Mac muted, sleeping, music playing, quiet hours).
// Foundation only: no AVFoundation, no clocks (time is passed in). Tests: Tests/test-sounds.sh.

enum SoundCategory: String, CaseIterable, Sendable {
    case agent, pet, effects
    var title: String {
        switch self { case .agent: return "Agent"; case .pet: return "Pet"; case .effects: return "Effects" }
    }
}

enum SoundID: String, CaseIterable, Sendable {
    case chirp, chime, attention, blip, whoosh, thud, pop, step

    var category: SoundCategory {
        switch self {
        case .chime, .attention, .blip: return .agent
        case .chirp, .pop, .step: return .pet
        case .whoosh, .thud: return .effects
        }
    }
    /// Minimum seconds between two plays of this sound.
    var cooldown: Double {
        switch self {
        case .chirp: return 1.2
        case .chime: return 3.0
        case .attention: return 3.0
        case .blip: return 2.0
        case .whoosh: return 0.8
        case .thud: return 0.22
        case .pop: return 1.5
        case .step: return 0.18   // at most ~5 taps a second
        }
    }
    /// Relative loudness before the master volume (everything is meant to be quiet; steps are tiny).
    var baseGain: Double {
        switch self {
        case .chirp: return 0.8
        case .chime: return 0.75
        case .attention: return 0.7
        case .blip: return 0.7
        case .whoosh: return 0.6
        case .thud: return 0.9
        case .pop: return 0.75
        case .step: return 0.35
        }
    }
    /// After the key sound played, this sound is suppressed for the given seconds (so a chime and the celebrate "pop"
    /// that arrive together do not stack).
    static let suppressedAfter: [SoundID: [(SoundID, Double)]] = [
        .pop: [(.chime, 2.5)],
        .blip: [(.attention, 2.0), (.blip, 2.0)],
        .attention: [(.blip, 1.5)],
    ]
}

/// A moment that may deserve a sound (built from PetEvent / agent mood / reaction clip names in SoundEvents.swift).
enum SoundCue: Equatable, Sendable {
    case poke
    case thrown(speed: Double)
    case landed(speed: Double)
    case bounced(speed: Double)
    case wallHit, ceilingHit
    case agentNeedsYou, agentFinished, agentError
    case clip(String)
    case footstep
}

enum SoundMap {
    static let landingMinSpeed = 150.0
    static let bounceMinSpeed = 120.0

    /// The sound for a cue and a loudness multiplier (0...1), or nil for silence.
    static func sound(for cue: SoundCue) -> (id: SoundID, gain: Double)? {
        switch cue {
        case .poke: return (.chirp, 1)
        case .thrown(let s): return (.whoosh, clamp01(0.45 + s / 2400))
        case .landed(let s): return s >= landingMinSpeed ? (.thud, clamp01(0.35 + s / 1200)) : nil
        case .bounced(let s): return s >= bounceMinSpeed ? (.thud, clamp01(0.3 + s / 1200)) : nil
        case .wallHit, .ceilingHit: return (.thud, 1)
        case .agentNeedsYou: return (.attention, 1)
        case .agentFinished: return (.chime, 1)
        case .agentError: return (.blip, 1)
        case .footstep: return (.step, 1)
        case .clip(let name):
            switch name {
            case "love": return (.chirp, 1)
            case "celebrate": return (.pop, 1)
            case "surprised": return (.blip, 0.8)
            default: return nil
            }
        }
    }
    static func clamp01(_ v: Double) -> Double { min(max(v, 0), 1) }
}

/// Quiet hours: a daily window in minutes since midnight; may wrap past midnight (22:00 to 07:00). start == end = never.
struct QuietHours: Equatable, Sendable {
    var enabled = false
    var startMinute = 22 * 60
    var endMinute = 7 * 60
    func contains(minuteOfDay m: Int) -> Bool {
        guard enabled, startMinute != endMinute else { return false }
        return startMinute < endMinute ? (m >= startMinute && m < endMinute) : (m >= startMinute || m < endMinute)
    }
}

/// Preference keys and values (`pengu.pref.sound*`), read live.
struct SoundPrefs: Equatable, Sendable {
    static let enabledKey = "pengu.pref.soundEnabled"
    static let volumeKey = "pengu.pref.soundVolume"
    static let agentKey = "pengu.pref.soundAgent"
    static let petKey = "pengu.pref.soundPet"
    static let effectsKey = "pengu.pref.soundEffects"
    static let stepsKey = "pengu.pref.soundSteps"
    static let quietKey = "pengu.pref.soundQuiet"
    static let quietStartKey = "pengu.pref.soundQuietStart"   // hour 0...23
    static let quietEndKey = "pengu.pref.soundQuietEnd"
    static let allKeys = [enabledKey, volumeKey, agentKey, petKey, effectsKey, stepsKey, quietKey, quietStartKey, quietEndKey]
    static let defaultVolume = 0.35

    var enabled = true
    var volume = SoundPrefs.defaultVolume
    var agent = true
    var pet = true
    var effects = true
    /// Footstep taps: off by default.
    var steps = false
    var quiet = QuietHours()

    func categoryOn(_ c: SoundCategory) -> Bool {
        switch c { case .agent: return agent; case .pet: return pet; case .effects: return effects }
    }

    static func load(from d: UserDefaults = .standard) -> SoundPrefs {
        var p = SoundPrefs()
        p.enabled = d.object(forKey: enabledKey) as? Bool ?? true
        p.volume = min(max(d.object(forKey: volumeKey) as? Double ?? defaultVolume, 0), 1)
        p.agent = d.object(forKey: agentKey) as? Bool ?? true
        p.pet = d.object(forKey: petKey) as? Bool ?? true
        p.effects = d.object(forKey: effectsKey) as? Bool ?? true
        p.steps = d.object(forKey: stepsKey) as? Bool ?? false
        p.quiet.enabled = d.object(forKey: quietKey) as? Bool ?? false
        p.quiet.startMinute = min(max(d.object(forKey: quietStartKey) as? Int ?? 22, 0), 23) * 60
        p.quiet.endMinute = min(max(d.object(forKey: quietEndKey) as? Int ?? 7, 0), 23) * 60
        return p
    }
    static func reset(in d: UserDefaults = .standard) { for k in allKeys { d.removeObject(forKey: k) } }
}

/// What is going on around the sound (all plain values, filled by SoundCenter).
struct SoundEnv: Equatable, Sendable {
    var macMuted = false
    var sleeping = false
    var musicPlaying = false
    var minuteOfDay = 12 * 60
}

enum SoundDecision: Equatable, Sendable {
    case play(gain: Double)
    case skip(Reason)
    enum Reason: Equatable, Sendable { case off, category, steps, muted, sleeping, music, quietHours, cooldown, suppressed, silentVolume }
}

/// Cooldown memory and the full gate. Time in seconds on any monotonic clock.
struct SoundGate: Sendable {
    private var last: [SoundID: Double] = [:]
    init() {}

    /// Decides and, when it says play, records the play time.
    mutating func request(_ id: SoundID, gain: Double, now: Double, prefs: SoundPrefs, env: SoundEnv) -> SoundDecision {
        guard prefs.enabled else { return .skip(.off) }
        guard prefs.categoryOn(id.category) else { return .skip(.category) }
        if id == .step && !prefs.steps { return .skip(.steps) }
        guard prefs.volume > 0.001 else { return .skip(.silentVolume) }
        if env.macMuted { return .skip(.muted) }
        if env.sleeping { return .skip(.sleeping) }
        if env.musicPlaying { return .skip(.music) }
        if prefs.quiet.contains(minuteOfDay: env.minuteOfDay) { return .skip(.quietHours) }
        if let t = last[id], now - t < id.cooldown { return .skip(.cooldown) }
        for (other, secs) in SoundID.suppressedAfter[id] ?? [] {
            if let t = last[other], now - t < secs { return .skip(.suppressed) }
        }
        last[id] = now
        return .play(gain: SoundMap.clamp01(prefs.volume * id.baseGain * gain))
    }

    mutating func reset() { last = [:] }
}

/// Detects foot landings from the walk step phase (an integer value is a landing).
struct StepDetector: Sendable {
    private var lastIndex: Int?
    init() {}
    /// True when a foot landed since the previous call while walking. Resets when not walking.
    mutating func update(phase: Double, walking: Bool) -> Bool {
        guard walking else { lastIndex = nil; return false }
        let i = Int(phase.rounded(.down))
        defer { lastIndex = i }
        guard let l = lastIndex else { return false }
        return i != l
    }
}

/// What decides whether the audio engine should be kept running (all plain values, filled by SoundCenter).
struct WarmInputs: Equatable, Sendable {
    var soundsOn = true        // master switch and at least one category
    var volumeOn = true        // volume above zero
    var macMuted = false
    var sleeping = false
    var quietHours = false
    var musicPlaying = false   // sounds are skipped while music plays, so there is nothing to keep warm for
}

/// The warm-engine state machine (pure; time passed in). The engine is kept running while Pengu is awake, sounds are
/// usable and something happened in the last `idleTimeout` seconds; a failed start backs off `retryBackoff` seconds.
struct SoundWarmPolicy: Sendable {
    static let idleTimeout = 90.0
    static let retryBackoff = 5.0
    /// Lead (seconds) for a sound scheduled right after an engine (re)start, so the attack is never clipped.
    static let startLead = 0.025
    /// An engine younger than this counts as "just started" for the lead.
    static let freshWindow = 1.0
    /// A panel Preview keeps the engine up this long regardless of the switches.
    static let previewHold = 4.0

    private(set) var lastActivity = -Double.infinity
    private(set) var retryAfter = -Double.infinity
    private(set) var forcedUntil = -Double.infinity
    init() {}

    /// A pet event, a sound, or walking: refreshes the idle timer.
    mutating func noteActivity(now: Double) { lastActivity = now }
    /// A panel Preview: keep the engine up for the preview even if sounds are off, sleeping, etc.
    mutating func force(now: Double) { lastActivity = now; forcedUntil = now + Self.previewHold }
    mutating func startFailed(now: Double) { retryAfter = now + Self.retryBackoff }
    mutating func startSucceeded() { retryAfter = -.infinity }
    mutating func reset() { self = SoundWarmPolicy() }

    func mayAttemptStart(now: Double) -> Bool { now >= retryAfter }

    /// Should the engine be running at `now`?
    func shouldRun(now: Double, _ i: WarmInputs) -> Bool {
        if now < forcedUntil { return true }
        guard i.soundsOn, i.volumeOn, !i.macMuted, !i.sleeping, !i.quietHours, !i.musicPlaying else { return false }
        return now - lastActivity < Self.idleTimeout
    }

    /// Seconds to delay a sound: a small lead while the engine is brand new, none once it has been running a while.
    static func lead(engineAge: Double?) -> Double {
        guard let a = engineAge else { return startLead }
        return a < freshWindow ? startLead : 0
    }
}

/// Which of the player nodes plays the next sound. A node still playing would queue the new buffer behind its own
/// (late), so prefer a free node; with none free a footstep is dropped and anything else takes over the node that ends first.
/// Footsteps also leave one free node in reserve for real sounds.
enum NodePicker {
    struct Pick: Equatable, Sendable { var index: Int; var steal: Bool }

    static func pick(busyUntil: [Double], now: Double, isStep: Bool) -> Pick? {
        guard !busyUntil.isEmpty else { return nil }
        let free = busyUntil.indices.filter { busyUntil[$0] <= now }
        if isStep { return free.count >= 2 ? Pick(index: free.min { busyUntil[$0] < busyUntil[$1] }!, steal: false) : nil }
        if let i = free.min(by: { busyUntil[$0] < busyUntil[$1] }) { return Pick(index: i, steal: false) }
        return Pick(index: busyUntil.indices.min { busyUntil[$0] < busyUntil[$1] }!, steal: true)
    }
}
