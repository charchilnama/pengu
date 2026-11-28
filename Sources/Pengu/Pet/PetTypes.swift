import CoreGraphics
import Foundation
import simd

// Shared contract between the pet's motion (PetController: moves the window around the screen),
// its brain (PenguinBrain: moods, emotes, body animation) and its view (PetView: draws the penguin).

/// What the pet's body is doing this frame. Written by `PetController`, read by the brain.
struct PetMotion: Equatable {
    /// Travelling along the floor (the window is moving horizontally).
    var walking = false
    /// +1 = moving / facing screen right, -1 = left. Kept when the walk stops (last facing).
    var direction: CGFloat = 1
    /// Horizontal speed in points per second while walking.
    var speed: CGFloat = 0
    /// In the air: falling after a drop, or during a hop.
    var airborne = false
    /// Held by the mouse.
    var dragging = false
    /// Hop progress 0...1 while hopping, nil otherwise.
    var hop: Double? = nil
    /// Standing still and looking around (not sleeping).
    var lookingAround = false
    /// Asleep (decided by the controller from idleness).
    var sleeping = false
    /// Resting awake: sitting down for a while (the controller's "rest" activity).
    var sitting = false
    /// Cursor position relative to the penguin's head, in points (screen coordinates, y up).
    var cursorOffset = CGVector(dx: 0, dy: 0)
    /// Window velocity while thrown (pt/s, screen coordinates, y up); zero otherwise.
    var flightVelocity = CGVector(dx: 0, dy: 0)
    /// Body spin while thrown (rad/s, positive = clockwise on screen: flying right spins positive); 0 otherwise.
    var spin: Double = 0
    /// Stuck to a wall or the ceiling after a hard hit (splat / bonk), before it slides down or falls.
    var stuck = false
    /// While dragging: the pointer / window velocity (pt/s, screen coordinates, y up; least squares over the last 0.1 s).
    var dragVelocity = CGVector(dx: 0, dy: 0)
    /// Height of the panel above the floor position (pt), kept up to date while dragging and flying.
    var heightAboveFloor: CGFloat = 0
}

/// One-off things that happen to the pet.
enum PetEvent: Equatable {
    /// Single click on the body.
    case poke
    /// Picked up by the mouse / put down.
    case pickedUp
    /// Let go gently (release speed < 225 pt/s); the pet falls. `height` = panel height above the floor (pt),
    /// `speed` = release speed (pt/s). Match with `case .dropped:` when the payload is not needed.
    case dropped(height: CGFloat = 0, speed: CGFloat = 0)
    /// Let go fast (>= 225 pt/s): flung. `velocity` in pt/s, screen coordinates, y up; length >= 1150 = rocket.
    case thrown(velocity: CGVector)
    /// Hit the floor or a wall without sticking. `speed` = speed into the surface (pt/s, > 60),
    /// `normal` = surface normal pointing into the screen (floor (0,1), left wall (1,0), right wall (-1,0), ceiling (0,-1)).
    case bounced(speed: CGFloat, normal: CGVector)
    /// Hard wall hit (>= 325 pt/s): sticks, then slides down. `side`: -1 left wall, +1 right wall.
    case wallSplat(side: Int)
    /// Hard ceiling hit (>= 325 pt/s): sticks briefly, then falls.
    case ceilingBonk
    /// A throw flight ended: the pet is at rest on the floor (then normal standing/idle logic).
    case settled
    /// Landed on the floor; `speed` = fall speed in pt/s (hard landing > 400).
    case landed(speed: CGFloat)
    /// A hop starts (the controller moves the window along the arc).
    case hopStart
    /// Fell asleep / woke up.
    case fellAsleep, wokeUp
    /// What the AI agents are doing changed (from the session store). The brain reacts; the controller keeps the
    /// pet still while the card is open.
    case agent(AgentMood)
    /// Play a reaction clip by name (Brain/Reactions, e.g. "love"): menu preview, and later automatic triggers.
    case react(String)
}

/// How the agents' state looks to the pet (derived from the session store / attention notifications).
enum AgentMood: Equatable {
    /// A permission or question is waiting for the user.
    case needsYou
    /// A session finished successfully.
    case finished
    /// A session failed or hit an error.
    case error
    /// At least one session is working (the pet may look busy; P2 designs this properly).
    case working
    /// Nothing waiting, nothing working.
    case quiet
}

/// The brain: turns motion + events into the penguin's animation. Implemented by `PenguinBrain`.
@MainActor
protocol PetBrain: AnyObject {
    /// Every frame, before the penguin is drawn.
    func update(motion: PetMotion, dt: Double)
    func handle(_ event: PetEvent)
    /// While true the controller keeps the pet still (dizzy, annoyed, a reaction playing).
    var wantsToStayStill: Bool { get }
    /// While non-nil, `.falling` clamps the downward speed (pt/s) to this (parachute ~90, hat ~110). Default nil.
    var fallSpeedLimit: CGFloat? { get }
}

extension PetBrain {
    var fallSpeedLimit: CGFloat? { nil }
}

// MARK: - Customisation (panel settings)

/// How lively the pet is: how often it roams, sits, sleeps.
enum ActivityLevel: Int, CaseIterable, Sendable {
    case calm = 0, normal, lively

    var label: String { ["Calm", "Normal", "Lively"][rawValue] }
    /// Multiplier on the pause between activities (calm waits longer).
    var pauseFactor: Double { [1.8, 1.0, 0.55][rawValue] }
    /// Multiplier on the "fall asleep after" delay (calm dozes off sooner, lively stays up longer).
    var sleepFactor: Double { [0.7, 1.0, 1.5][rawValue] }
    /// Cumulative weights walk / look / hop (rest takes the rest) when roaming; look / rest (hop takes the rest) when not.
    var roamingCuts: (walk: Double, look: Double, hop: Double) {
        [(0.35, 0.60, 0.65), (0.55, 0.75, 0.85), (0.70, 0.82, 0.95)][rawValue]
    }
    var stationaryCuts: (look: Double, rest: Double) {
        [(0.30, 0.90), (0.45, 0.80), (0.40, 0.60)][rawValue]
    }
}

/// How often the brain plays a random idle reaction (stretch, head scratch, love, wink).
enum IdleFrequency: Int, CaseIterable, Sendable {
    case off = 0, rare, normal, often

    var label: String { ["Off", "Rare", "Normal", "Often"][rawValue] }
    /// Seconds between reactions (min...max), nil = never.
    var interval: ClosedRange<Double>? {
        switch self {
        case .off: nil
        case .rare: 90...180
        case .normal: 40...90
        case .often: 18...40
        }
    }
}

/// Fur shell detail: Auto follows the pixel height (the original behaviour).
enum FurQuality: Int, CaseIterable, Sendable {
    case auto = 0, low, high

    var label: String { ["Auto", "Low", "High"][rawValue] }
    /// Final fur shell scale for a given automatic recommendation (0.5...1).
    func shellScale(auto: Float) -> Float {
        switch self {
        case .auto: auto
        case .low: min(auto, 0.5)
        case .high: 1
        }
    }
}

/// Settings the pet reads (a plain value; `PenguSettings` pushes its values here, tools and tests use the defaults).
struct PetPrefs: Equatable, Sendable {
    static let sizeRange: ClosedRange<Double> = 60...160
    static let speedRange: ClosedRange<Double> = 50...150

    var sizePercent: Double = 100
    var walkSpeedPercent: Double = 100
    var activity: ActivityLevel = .normal
    var idleReactions: IdleFrequency = .normal
    /// Automatic reactions to agent activity (typing, thinking, waiting, celebrate, surprised, shiver...). See `ReactionPolicy`.
    var reactToAgents = true
    var fallScenes = true
    var throwEffects = true
    var reduceMotion = false
    var alwaysOnTop = true
    var allSpaces = true
    var furQuality: FurQuality = .auto

    /// Window scale factor (1 = the original 200x240 pt window).
    var scale: CGFloat { CGFloat(min(max(sizePercent, Self.sizeRange.lowerBound), Self.sizeRange.upperBound) / 100) }
    var walkFactor: Double { min(max(walkSpeedPercent, Self.speedRange.lowerBound), Self.speedRange.upperBound) / 100 }
    /// Big fall scenes (parachute, plane, hat, cape).
    var allowsFallScenes: Bool { fallScenes && !reduceMotion }
    /// Drag held effects, throw trails, impacts and the dizzy overlay.
    var allowsThrowEffects: Bool { throwEffects && !reduceMotion }
    /// The small "boing" hop with dust after a short drop (off with Reduce motion: a plain landing squash remains).
    var allowsSmallDropScene: Bool { !reduceMotion }

    enum Section: CaseIterable, Sendable { case size, behaviour, effects, window, quality }

    /// Puts one panel section back to its defaults.
    mutating func reset(_ section: Section) {
        let d = PetPrefs()
        switch section {
        case .size: sizePercent = d.sizePercent
        case .behaviour: walkSpeedPercent = d.walkSpeedPercent; activity = d.activity; idleReactions = d.idleReactions; reactToAgents = d.reactToAgents
        case .effects: fallScenes = d.fallScenes; throwEffects = d.throwEffects; reduceMotion = d.reduceMotion
        case .window: alwaysOnTop = d.alwaysOnTop; allSpaces = d.allSpaces
        case .quality: furQuality = d.furQuality
        }
    }

    /// Clamps the sliders to their ranges.
    var clamped: PetPrefs {
        var p = self
        p.sizePercent = min(max(sizePercent, Self.sizeRange.lowerBound), Self.sizeRange.upperBound)
        p.walkSpeedPercent = min(max(walkSpeedPercent, Self.speedRange.lowerBound), Self.speedRange.upperBound)
        return p
    }

    enum Key {
        static let size = "pengu.pref.sizePercent", walk = "pengu.pref.walkSpeedPercent", activity = "pengu.pref.activity"
        static let idle = "pengu.pref.idleReactions", fall = "pengu.pref.fallScenes", throwFX = "pengu.pref.throwEffects"
        static let reduce = "pengu.pref.reduceMotion", top = "pengu.pref.alwaysOnTop", spaces = "pengu.pref.allSpaces"
        static let fur = "pengu.pref.furQuality", reactAgents = "pengu.pref.reactToAgents"
    }

    /// Reads the saved values (missing or invalid keys fall back to the defaults).
    static func load(from d: UserDefaults) -> PetPrefs {
        var p = PetPrefs()
        func num(_ k: String) -> Double? { d.object(forKey: k) as? Double }
        func flag(_ k: String) -> Bool? { d.object(forKey: k) as? Bool }
        if let v = num(Key.size) { p.sizePercent = v }
        if let v = num(Key.walk) { p.walkSpeedPercent = v }
        if let v = (d.object(forKey: Key.activity) as? Int).flatMap(ActivityLevel.init(rawValue:)) { p.activity = v }
        if let v = (d.object(forKey: Key.idle) as? Int).flatMap(IdleFrequency.init(rawValue:)) { p.idleReactions = v }
        if let v = flag(Key.reactAgents) { p.reactToAgents = v }
        if let v = flag(Key.fall) { p.fallScenes = v }
        if let v = flag(Key.throwFX) { p.throwEffects = v }
        if let v = flag(Key.reduce) { p.reduceMotion = v }
        if let v = flag(Key.top) { p.alwaysOnTop = v }
        if let v = flag(Key.spaces) { p.allSpaces = v }
        if let v = (d.object(forKey: Key.fur) as? Int).flatMap(FurQuality.init(rawValue:)) { p.furQuality = v }
        return p.clamped
    }

    func save(to d: UserDefaults) {
        d.set(sizePercent, forKey: Key.size); d.set(walkSpeedPercent, forKey: Key.walk)
        d.set(activity.rawValue, forKey: Key.activity); d.set(idleReactions.rawValue, forKey: Key.idle)
        d.set(fallScenes, forKey: Key.fall); d.set(throwEffects, forKey: Key.throwFX); d.set(reduceMotion, forKey: Key.reduce)
        d.set(alwaysOnTop, forKey: Key.top); d.set(allSpaces, forKey: Key.spaces); d.set(furQuality.rawValue, forKey: Key.fur)
        d.set(reactToAgents, forKey: Key.reactAgents)
    }

    /// The values the pet reads right now. Written on the main thread by the settings object.
    nonisolated(unsafe) static var current = PetPrefs()
}

/// Random idle reactions: counts down while the pet is idle and awake, then names a reaction to play.
struct IdleReactionScheduler {
    static let reactions = ["stretch", "head-scratch", "love", "wink"]

    private(set) var remaining: Double
    private(set) var frequency: IdleFrequency
    private let random: () -> Double

    init(frequency: IdleFrequency, random: @escaping () -> Double) {
        self.frequency = frequency
        self.random = random
        self.remaining = 0
        self.remaining = Self.nextDelay(frequency, roll: random())
    }

    static func nextDelay(_ f: IdleFrequency, roll: Double) -> Double {
        guard let r = f.interval else { return .infinity }
        return r.lowerBound + min(max(roll, 0), 1) * (r.upperBound - r.lowerBound)
    }

    mutating func setFrequency(_ f: IdleFrequency) {
        guard f != frequency else { return }
        frequency = f
        remaining = Self.nextDelay(f, roll: random())
    }

    /// Advance by `dt`. The clock only runs while `eligible` (idle, awake, not walking, not busy, card closed).
    /// Returns a reaction name when one should play now.
    mutating func tick(dt: Double, eligible: Bool) -> String? {
        guard frequency != .off, eligible else { return nil }
        remaining -= dt
        guard remaining <= 0 else { return nil }
        remaining = Self.nextDelay(frequency, roll: random())
        let i = min(Self.reactions.count - 1, Int(random() * Double(Self.reactions.count)))
        return Self.reactions[i]
    }
}
