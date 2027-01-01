import CoreGraphics
import Foundation
import simd

/// Pengu's own character brain: turns `PetMotion` + `PetEvent` into the penguin's body animation, eyes and gaze.
/// The window moves (PetController); the brain only animates in place. Everything is smoothed with dt.
///
/// Sign conventions (verified with tools/brainlab renders): root yaw > 0 turns the face toward screen right;
/// head yaw > 0 looks to screen right; head pitch > 0 looks down.
@MainActor
final class PenguinBrain: PetBrain {
    /// Couple mode: him / her behave a little differently. `.neutral` (default) changes nothing.
    var personality = CouplePersonality.neutral
    // MARK: tuning
    enum K {
        static let walkYaw = 0.75            // rad, body turn toward travel direction
        static let headYawMax = 0.35         // rad, cursor follow
        static let headPitchMax = 0.2
        static let cursorReach = 250.0       // pt for ~full gaze deflection
        static let hardLanding = 400.0       // pt/s
        static let dizzyPokes = 3, dizzyWindow = 2.0
        static let annoyedDuration = 0.9, dizzyDuration = 2.5, wobbleDuration = 1.0, yawnDuration = 2.0
        static let sleepPitch = 0.25, sleepTilt = 0.12
        static let breathHz = 0.25, breathAmp = 0.015
        static let microInterval = 6.0...15.0
        // agent reactions
        static let alertLook = 1.2, alertStill = 1.5   // s head turns to the user / pet kept still
        static let finishedDuration = 2.5, errorDuration = 2.0, glanceDuration = 1.0
        static let glanceInterval = 8.0...15.0
        // sitting
        // (pose numbers live in SitMotion, Brain/SitCarry.swift)
    }

    private let renderer: PenguinRenderer
    private let animator: PenguinAnimator
    private let random: () -> Double
    private var blink: BlinkScheduler
    private var pokes = PokeCounter()

    private(set) var wantsToStayStill = false
    /// The playing clip's per-beat window order request (`ReactionPose.inFront`), read by the couple director.
    private(set) var frontRequest: Bool?
    /// While non-nil the controller clamps the downward fall speed (pt/s): set by a running fall scene, cleared on landing.
    var fallSpeedLimit: CGFloat?
    /// The vector effects overlay this brain drives (fall scenes). nil in tools that have no overlay.
    var effects: EffectsHost? {
        didSet { effects?.onSceneEnded = { [weak self] in self?.fallSpeedLimit = nil } }
    }
    private var lastSceneID: String?
    private var smallDropPending = false

    // time
    private var t = 0.0
    // reaction timers (seconds since start; negative = inactive)
    private var annoyedT = -1.0, dizzyT = -1.0, wobbleT = -1.0, yawnT = -1.0
    private var landT = -1.0, landAmp = 0.0
    private var hopHappyT = -1.0
    private var microT = -1.0, microKind = 0, microSign = 1.0, microDur = 1.0
    private var nextMicro = 9.0
    private var wasHopping = false
    private var wasSleeping = false

    // smoothed channels
    private var yaw = 0.0, headYaw = 0.0, headPitch = 0.0, headRoll = 0.0
    private var gx = 0.0, gy = 0.0
    private var flipRaise = 0.0, flapAmp = 0.0, dangle = 0.0, swayAmp = 0.0
    private var eyeScale = 1.0, happy = 0.0, beak = 0.0
    private var animHeadK = 1.0, animBodyK = 1.0, sleepW = 0.0
    private var squashBase = 0.0
    // agent mood
    private var mood: AgentMood = .quiet
    private var alertT = -1.0, finishedT = -1.0, errorT = -1.0, glanceT = -1.0, glanceSign = 1.0
    private var flutterT = -1.0
    private var nextFlutter = 1.5
    private var glanceTimer: IntervalTimer
    /// Random idle reactions (stretch, head scratch, love, wink); frequency comes from the panel setting.
    var idleReactions: IdleReactionScheduler
    /// Set by the controller while the agent card is open (no random reactions then).
    var idleReactionsBlocked = false
    private var sitMotion = SitMotion()
    private var sitPose = SitPose()
    private var carryPend = CarryPendulum()
    private var carrySway = 0.0
    private var agentFlapHz = 0.0
    // reaction clips (P2): additive pose from Reactions/*.swift
    private var reactions = ReactionPlayer()
    // AUTOMATIC REACTIONS (1/5): agent / app moments -> clips, chosen by the pure ReactionPolicy (Brain/ReactionPolicy.swift).
    /// False for preview brains (the panel stage), which must not react to the real agents or the clock.
    var automaticReactions = true
    private var policy = ReactionPolicy()
    /// The clip the brain started on its own (policy or idle scheduler) and its priority; foreign clips (menu / chat) are not tracked.
    private var autoClip: (name: String, priority: Int)?
    /// Wall-clock time of the last user interaction (poke, drag, wake), for the "welcome back" reaction.
    private var lastTouch = Date().timeIntervalSinceReferenceDate
    private var hourCache = 12, nextHourCheck = 0.0
    // MUSIC DANCE (1/2): repeats the dance clip with pauses while MusicSignal says music plays (Sources/Pengu/Music/).
    private var musicCycle = MusicDanceCycle(danceDuration: DanceReaction.duration, random: makeBrainRNG(seed: UInt32.random(in: 1...UInt32.max)))

    // BEAT DANCE (1/2): beat-driven pose, blended with the fixed dance clip (Sources/Pengu/Brain/Reactions/BeatDance.swift).
    private var beatDancer = BeatDancer()
    // GROOVE LAYER (1/3): additive beat / sway pose on walking, sitting and the gaps between dances + walk cadence nudge
    // (Sources/Pengu/Brain/Reactions/BeatDanceGroove.swift).
    private var groove = GrooveLayer()
    private var cadence = WalkCadence()
    private var grooveBpm = 0.0, grooveBeatPos = 0.0

    init(renderer: PenguinRenderer) {
        self.renderer = renderer
        self.random = makeBrainRNG(seed: UInt32.random(in: 1...UInt32.max))
        self.blink = BlinkScheduler(random: makeBrainRNG(seed: UInt32.random(in: 1...UInt32.max)))
        self.glanceTimer = IntervalTimer(range: K.glanceInterval, random: makeBrainRNG(seed: UInt32.random(in: 1...UInt32.max)))
        self.idleReactions = IdleReactionScheduler(frequency: PetPrefs.current.idleReactions,
                                                   random: makeBrainRNG(seed: UInt32.random(in: 1...UInt32.max)))
        self.animator = PenguinAnimator(rest: PenguinBrain.makeRest(renderer))
        renderer.shadow = true
        nextMicro = 6 + random() * 9
    }

    private static func makeRest(_ r: PenguinRenderer) -> PenguinRest {
        var rest = PenguinRest()
        func tr(_ n: String) -> PenguinNodeTransform {
            var x = PenguinNodeTransform()
            if let p = r.restPose(n) { x.position = p.position; x.scale = p.scale }
            return x
        }
        rest.root = tr("root"); rest.body = tr("body"); rest.head = tr("head")
        rest.flipperL = tr("flipper_L"); rest.flipperR = tr("flipper_R")
        rest.footL = tr("foot_L"); rest.footR = tr("foot_R"); rest.beakLower = tr("beak_lower")
        rest.flipperL.rotation = SIMD3(0, 0, PenguinRenderer.flipperRest)
        rest.flipperR.rotation = SIMD3(0, 0, -PenguinRenderer.flipperRest)
        return rest
    }

    // MARK: events

    func handle(_ event: PetEvent) {
        SoundCenter.shared.observe(event, pitch: personality.voicePitch)   // SOUNDS: one tiny hook (Sound/SoundCenter.swift)
        switch event {
        case .poke:
            noteInteraction(fromSleep: false)
            if pokes.poke(at: t) {
                dizzyT = 0; annoyedT = -1; microT = -1
            } else if dizzyT < 0 {
                annoyedT = 0; microT = -1
            }
        case .pickedUp:
            noteInteraction(fromSleep: false)
            microT = -1; landT = -1
            abortScene()
            startDrag()
        case .dropped(let height, _):
            abortScene()
            startFall(height: height)
        case .thrown(let v):
            if let d = dragScene { d.onThrown(v) } else {
                abortScene()
                if let d = startDrag() { d.onThrown(v) }
            }
        case .bounced(let speed, let normal):
            dragScene?.onBounced(speed: Double(speed), normal: normal)
        case .wallSplat(let side):
            dragScene?.onWallSplat(side: side)
        case .ceilingBonk:
            dragScene?.onCeilingBonk()
        case .settled:
            dragScene?.onSettled()
        case .landed(let speed):
            let s = Double(speed)
            fallSpeedLimit = nil
            if smallDropPending {
                smallDropPending = false
                reactions.stop()
                effects?.play(SmallDropScene())
                break
            }
            if let sc = effects?.scene {
                sc.windowLanded()   // the scene plays its own landing
                break
            }
            landT = 0
            landAmp = BrainMath.landingAmp(speed: s)
            if s > K.hardLanding { wobbleT = 0 }
        case .hopStart:
            hopHappyT = 0; microT = -1
        case .fellAsleep:
            abortScene()
            annoyedT = -1; dizzyT = -1; wobbleT = -1; yawnT = -1; microT = -1
        case .wokeUp:
            noteInteraction(fromSleep: true)
            abortScene()
            yawnT = 0; microT = -1
        case .react(let name):
            if name.hasPrefix("drag.") || name.hasPrefix("throw.") {
                if let d = DragThrowScene.preview(name), let effects {
                    reactions.stop(); microT = -1
                    abortScene()
                    effects.play(d)
                }
            } else if name.hasPrefix("fall.") {
                if let type = FallDirector.named(name) { playScene(type, live: false, height: 0) }
            } else if let r = ReactionCatalog.named(name) { reactions.play(r); microT = -1; autoClip = nil }   // previews / chat: never auto-interrupted
        case .agent(let new):
            let old = mood
            mood = new
            guard new != old else { break }
            alertT = -1; finishedT = -1; errorT = -1; glanceT = -1; flutterT = -1
            glanceTimer.reset()
            switch new {
            case .needsYou: alertT = 0; nextFlutter = 1.8; microT = -1
            case .finished: finishedT = 0; microT = -1
            case .error: errorT = 0; microT = -1
            case .working, .quiet: break
            }
        }
    }

    // MARK: automatic reactions (2/5): inputs

    /// Called by the controller for each agent trigger (router / store notifications). Cheap; the clip is picked in `update`.
    func agentTrigger(_ trigger: ReactionTrigger) {
        guard automaticReactions else { return }
        policy.submit(trigger, now: Date().timeIntervalSinceReferenceDate)
    }

    /// Pokes, drags and wake-ups count as "the user is back": after a long absence that earns a stretch (woken) or a wink.
    private func noteInteraction(fromSleep: Bool) {
        let now = Date().timeIntervalSinceReferenceDate
        let absence = now - lastTouch
        lastTouch = now
        guard automaticReactions, absence >= ReactionPolicy.Tuning.longAbsence else { return }
        policy.submit(.returned(absence: absence, fromSleep: fromSleep), now: now)
    }

    // MARK: fall scenes

    /// The running drag / throw scene, if any.
    private var dragScene: DragThrowScene? { effects?.scene as? DragThrowScene }
    private var sceneDizzyWas = false

    /// Starts the drag / throw scene (held phase) for the live pet.
    @discardableResult
    private func startDrag() -> DragThrowScene? {
        guard let effects, PetPrefs.current.allowsThrowEffects else { return nil }
        reactions.stop(); microT = -1
        let d = DragThrowScene()
        d.startHeld()
        effects.play(d)
        return d
    }

    private func abortScene() {
        smallDropPending = false
        if effects?.isActive == true { effects?.stop() }
        fallSpeedLimit = nil
    }

    private func startFall(height h: CGFloat) {
        guard let effects else { return }
        let prefs = PetPrefs.current
        if prefs.allowsFallScenes, let type = FallDirector.pick(height: h, last: lastSceneID, roll: random()) {
            playScene(type, live: true, height: h)
        } else if h > 1 && prefs.allowsSmallDropScene {
            smallDropPending = true
        }
        _ = effects
    }

    /// Starts a scene. `live` = the real window is falling (the scene waits in the air for `.landed`).
    private func playScene(_ type: FallScene.Type, live: Bool, height: CGFloat) {
        guard let effects else { return }
        reactions.stop(); microT = -1
        let scene = type.init()
        scene.live = live
        if live { scene.configureLive(height: height) }
        lastSceneID = type.id
        effects.play(scene)
        fallSpeedLimit = live ? scene.windowFallLimit() : nil
    }

    // MARK: frame

    func update(motion m: PetMotion, dt rawDt: Double) {
        let dt = BrainMath.clamp(rawDt, 0, 0.1)
        t += dt
        func adv(_ v: inout Double, _ dur: Double) { if v >= 0 { v += dt; if v > dur { v = -1 } } }
        adv(&annoyedT, K.annoyedDuration); adv(&dizzyT, K.dizzyDuration); adv(&wobbleT, K.wobbleDuration)
        adv(&yawnT, K.yawnDuration); adv(&landT, 1.5); adv(&hopHappyT, 0.55)
        if alertT >= 0 { alertT += dt }          // runs while the mood stays .needsYou
        adv(&finishedT, K.finishedDuration); adv(&errorT, K.errorDuration); adv(&glanceT, K.glanceDuration)
        if microT >= 0 { microT += dt; if microT > microDur { microT = -1 } }

        let hopping = m.hop != nil
        let sleeping = m.sleeping
        if sleeping && !wasSleeping { annoyedT = -1; dizzyT = -1; wobbleT = -1; microT = -1 }
        wasSleeping = sleeping
        wasHopping = hopping

        // A live fall scene may steer the window's descent (short-fall fitting, rescue-plane carry); the controller reads it each tick.
        if fallSpeedLimit != nil, let sc = effects?.scene, sc.live { fallSpeedLimit = sc.windowFallLimit() }

        if let d = dragScene { d.feed(DragInput(m), dt: dt) }
        let sceneRx = effects?.advance(dt: dt)
        let sceneOn = sceneRx != nil
        // The scene's dizzy look (shaking, hard impacts) borrows the head wobble of the poke-dizzy reaction.
        let sceneDizzy = sceneOn && (dragScene?.dizzyActive ?? false)
        if sceneDizzy {
            if dizzyT < 0 { dizzyT = 0 } else if dizzyT > 1.5 { dizzyT = 0.6 }
        } else if sceneDizzyWas && dizzyT >= 0 && dizzyT < K.dizzyDuration - 0.5 {
            dizzyT = K.dizzyDuration - 0.5
        }
        sceneDizzyWas = sceneDizzy
        let carried = m.dragging || (m.airborne && !hopping && !sceneOn)
        let walking = m.walking && !carried && !hopping && !sleeping
        let reacting = annoyedT >= 0 || dizzyT >= 0 || wobbleT >= 0
        let agentBusy = finishedT >= 0 || errorT >= 0
        var rx = reactions.update(dt: dt)
        if let sp = sceneRx { rx = sp }
        frontRequest = rx.inFront
        wantsToStayStill = sceneOn || reacting || yawnT >= 0 || (alertT >= 0 && alertT < K.alertStill) || reactions.staysStill
        let sitting = m.sitting && !sleeping && !carried && !walking && !hopping

        animator.setState(walking ? .walk : .idle)
        // GROOVE LAYER (2/3): walk cadence follows the beat (step on the beat), within WalkCadence's limits. Uses last frame's
        // groove clock; the multiplier is smoothed, so the one-frame lag is invisible. 1.0 whenever the layer is off.
        let baseWalkRate = min(max(PetPrefs.current.walkFactor, 0.75), 1.35)
        let cadenceOn = walking && groove.weight > 0.05 && groove.locked && !PetPrefs.current.reduceMotion
        let cadenceMul = cadence.update(dt: dt, enabled: cadenceOn, bpm: groove.locked ? grooveBpm : 0, beatPos: grooveBeatPos,
                                        stepPhase: animator.walkStepPhase, baseRate: baseWalkRate)
        animator.walkRate = baseWalkRate * cadenceMul
        animator.update(dt: dt)
        SoundCenter.shared.walkFrame(stepPhase: animator.walkStepPhase, walking: walking)   // SOUNDS: footsteps (off by default)

        // ---- idle micro behaviours
        let calm = !walking && !carried && !hopping && !sleeping && !reacting && yawnT < 0 && !m.lookingAround && alertT < 0 && !agentBusy && !reactions.isPlaying
        if calm && microT < 0 {
            nextMicro -= dt
            if nextMicro <= 0 {
                microKind = Int(random() * 3) % 3
                microSign = random() < 0.5 ? -1 : 1
                microDur = [0.9, 1.2, 2.2][microKind]
                microT = 0
                nextMicro = K.microInterval.lowerBound + random() * (K.microInterval.upperBound - K.microInterval.lowerBound)
            }
        }
        // Random idle reactions: only while idle, awake, standing, nothing else going on and the card closed.
        let idleEligible = calm && microT < 0 && !sitting && mood == .quiet && !idleReactionsBlocked && !wantsToStayStill && !sceneOn
        let wallNow = Date().timeIntervalSinceReferenceDate
        if var name = idleReactions.tick(dt: dt, eligible: idleEligible && (!automaticReactions || policy.globalGapOK(now: wallNow))) {
            // COUPLE: his / her taste in idle clips (weights; empty = the scheduler's uniform pick, untouched)
            if !personality.idleWeights.isEmpty {
                let extra = personality.idleWeights.keys.filter { !IdleReactionScheduler.reactions.contains($0) && ReactionCatalog.named($0) != nil }.sorted()
                name = personality.pickIdle(roll: random(), from: IdleReactionScheduler.reactions + extra) ?? name
            }
          if let r = ReactionCatalog.named(name) {
            reactions.play(r)
            SoundCenter.shared.clipStarted(name, pitch: personality.voicePitch)   // SOUNDS
            microT = -1
            autoClip = (name, ReactionPolicy.ambientPriority)
            policy.notePlayed(name, now: wallNow)   // idle clips share the global minimum gap
          }
        }
        // MUSIC DANCE (2/2): same gates as the idle reactions, except a running dance is fine and a working agent is fine
        // (a waiting question / permission request, an open card, sleeping, drag / flight, scenes and other reactions block it).
        let musicBusy = reactions.isPlaying && reactions.type?.name != DanceReaction.name
        let musicEligible = !walking && !carried && !hopping && !sleeping && !reacting && yawnT < 0 && !m.lookingAround
            && alertT < 0 && !agentBusy && mood != .needsYou && !sitting && !idleReactionsBlocked && !sceneOn && !musicBusy
        // BEAT DANCE (2/2): while the beat is locked the beat pose replaces the fixed clip (continuous, no rests); when
        // confidence drops it fades back to the fixed dance. Same gates as above (musicEligible).
        let beatWanted = MusicPrefs.beatEnabled() && MusicSignal.shared.isPlaying && BeatSignal.shared.isLive
        var beatSnap = BeatSignal.shared.snapshot()
        let beatNow = ProcessInfo.processInfo.systemUptime
        if beatNow - beatSnap.stamp > 1.0 { beatSnap.confidence = 0 }            // stale analysis counts as no beat
        let beatWasOn = beatDancer.lock > 0
        let beatPose = beatDancer.update(dt: dt, now: beatNow, beat: beatSnap, active: beatWanted && musicEligible)
        if beatDancer.lock > 0 {
            rx = ReactionPose.mixed(rx, beatPose, beatDancer.lock)
            wantsToStayStill = true
        }
        if beatDancer.locked {
            // beat dance in charge: no fixed-dance cycle; a fixed clip still fading out is stopped once fully replaced
            if beatDancer.lock >= 0.999 && reactions.type?.name == DanceReaction.name { reactions.stop() }
            musicCycle.resetIdle()
        } else if beatWasOn && beatDancer.lock > 0 && MusicSignal.shared.isPlaying && musicEligible && !reactions.isPlaying {
            // beat lost: bring the fixed dance in under the fading beat pose
            reactions.play(DanceReaction.self); musicCycle.resumeDancing()
        } else {
            switch musicCycle.tick(dt: dt, musicOn: MusicSignal.shared.isPlaying, eligible: musicEligible) {
            case .start: reactions.play(DanceReaction.self); microT = -1
            case .stop: if reactions.type?.name == DanceReaction.name { reactions.stop() }
            case .none: break
            }
        }
        // GROOVE LAYER (3/3): additive groove on walking / sitting / the gaps between dances. Standing with the beat locked
        // stays with the full beat dance above (`standYield`); the fixed dance clip also owns standing while it plays.
        // Gate: see GrooveGate (sleeping, drag / flight, scenes, other clips, needsYou, open card, reduce motion scaling...).
        do {
            var gc = GrooveContext()
            gc.prefOn = MusicPrefs.grooveEnabled()
            gc.musicPlaying = MusicSignal.shared.isPlaying
            gc.sleeping = sleeping; gc.carried = carried; gc.hopping = hopping; gc.sceneOn = sceneOn
            gc.reacting = reacting; gc.yawning = yawnT >= 0
            gc.agentAttention = alertT >= 0 || agentBusy || mood == .needsYou
            gc.cardOpen = idleReactionsBlocked
            gc.otherClip = reactions.isPlaying && reactions.type?.name != DanceReaction.name
            var gb = beatSnap
            if !(MusicPrefs.beatEnabled() && BeatSignal.shared.isLive) { gb.confidence = 0 }   // beat listening off: free sway only
            let standOwned = reactions.isPlaying && reactions.type?.name == DanceReaction.name
            var gi = GrooveLayer.Input(dt: dt, now: beatNow, beat: gb, active: GrooveGate.allows(gc),
                                       mode: walking ? .walking : (sitting ? .sitting : .standing))
            gi.intensity = GrooveLogic.intensity(activityIndex: PetPrefs.current.activity.rawValue)
            gi.reduceMotion = PetPrefs.current.reduceMotion
            gi.standYield = standOwned ? 0 : 1 - beatDancer.lock
            let go = groove.update(gi)
            grooveBpm = go.bpm; grooveBeatPos = go.beatPos
            if go.weight > 0 { rx = ReactionPose.add(rx, go.pose) }
        }
        // AUTOMATIC REACTIONS (3/5): ask the policy what (if anything) to play now. It never starts anything during a
        // scene, drag, flight or sleep, never cuts a preview / chat clip, and keeps cooldowns, priorities and the gap.
        if automaticReactions {
            if !reactions.isPlaying { autoClip = nil }
            let other = reacting || yawnT >= 0 || hopping          // poke shake, dizzy, yawn, hop
            let prefs = PetPrefs.current
            var ctx = ReactionContext()
            ctx.busy = mood == .working
            ctx.cardWaiting = mood == .needsYou
            ctx.dragging = m.dragging
            ctx.flying = m.airborne || hopping
            ctx.sleeping = sleeping
            ctx.walking = walking
            ctx.scenePlaying = sceneOn
            ctx.reactionPlaying = reactions.isPlaying || other
            if other { ctx.playingPriority = ReactionPolicy.foreignPriority }
            else if reactions.isPlaying {
                let name = reactions.type?.name
                ctx.playingPriority = name == autoClip?.name ? autoClip!.priority
                    : name == DanceReaction.name ? ReactionPolicy.ambientPriority      // music dance yields to attention
                    : ReactionPolicy.foreignPriority
            }
            ctx.reduceMotion = prefs.reduceMotion
            ctx.reactToAgents = prefs.reactToAgents
            ctx.idleReactions = prefs.idleReactions != .off
            ctx.idleCalm = idleEligible
            if t >= nextHourCheck { hourCache = Calendar.current.component(.hour, from: Date()); nextHourCheck = t + 60 }
            ctx.hour = hourCache
            ctx.roll = random()
            if autoClip?.priority == ReactionPolicy.busyPriority,
               ReactionPolicy.shouldStopBusyLoop(playing: reactions.type?.name, ctx: ctx) {
                reactions.stop(); autoClip = nil          // the agent stopped working: stop typing / thinking
                ctx.reactionPlaying = other; ctx.playingPriority = other ? ReactionPolicy.foreignPriority : 0
            }
            if let play = policy.tick(now: wallNow, ctx: ctx), let r = ReactionCatalog.named(play.clip) {
                reactions.play(r)
                SoundCenter.shared.clipStarted(play.clip, pitch: personality.voicePitch)   // SOUNDS
                autoClip = (play.clip, play.priority)
                microT = -1
            }
        }
        let micro = microT >= 0 ? BrainMath.envelope(microT, duration: microDur, attack: 0.25, release: 0.3) : 0

        // ---- targets
        let cursor = BrainMath.gaze(from: m.cursorOffset, reach: K.cursorReach)
        let dir = Double(m.direction >= 0 ? 1 : -1)
        var tYaw = 0.0, tHeadYaw = 0.0, tHeadPitch = 0.0, tHeadRoll = 0.0
        var tgx = cursor.x, tgy = cursor.y
        var tFlip = 0.0, tFlap = 0.0, tDangle = 0.0, tSway = 0.0
        var tEye = 1.0, tHappy = 0.0, tBeak = 0.0, tSquash = 0.0
        var tAnimHead = 1.0, tAnimBody = 1.0, tSleep = 0.0
        var headYawAdd = 0.0, headPitchAdd = 0.0, headRollAdd = 0.0   // un-smoothed oscillations
        var rollAdd = 0.0, squashAdd = 0.0

        // look at cursor (default for idle / looking around)
        tHeadYaw = K.headYawMax * cursor.x
        tHeadPitch = -K.headPitchMax * cursor.y

        if m.lookingAround && !walking && !carried && !hopping && !sleeping {
            let sweep = sin(t * 0.9) * 0.6
            tHeadYaw = K.headYawMax * BrainMath.clamp(cursor.x + sweep, -1, 1) * 1.1
            tgx = BrainMath.clamp(cursor.x * 0.5 + sweep * 1.2, -1, 1)
            tHeadRoll = 0.04 * sin(t * 0.9 + 1)
        }

        if walking {
            tYaw = dir * K.walkYaw
            tHeadYaw = dir * 0.12
            tHeadPitch = 0
            tgx = dir * 0.85; tgy = 0.05
            tAnimHead = 1
        }

        if hopping, let h = m.hop {
            tSquash = BrainMath.hopSquash(h)
            tFlip = 0.55 * sin(BrainMath.clamp(h, 0, 1) * .pi)
            tFlap = 0.25 * sin(BrainMath.clamp(h, 0, 1) * .pi)
            tDangle = 0.35 * sin(BrainMath.clamp(h, 0, 1) * .pi)
            tHeadPitch = -0.1 * sin(BrainMath.clamp(h, 0, 1) * .pi)
            tHappy = hopHappyT >= 0 ? BrainMath.envelope(hopHappyT, duration: 0.55, attack: 0.08, release: 0.2) : 0
            tHappy = max(tHappy, 0.0)
            if h > 0.1 && h < 0.9 { tHappy = max(tHappy, 0.9) }
            tBeak = 0.15
        } else if hopHappyT >= 0 {
            tHappy = BrainMath.envelope(hopHappyT, duration: 0.55, attack: 0.05, release: 0.3)
        }

        if carried {
            let e = sin(t * 2.6)
            tFlip = 0.75; tFlap = 0.5
            tDangle = 0.55
            tSway = 0                           // sway = carryPend (drag velocity); the drag scene swings the body itself
            tEye = 1.08
            tBeak = 0.18
            tHeadPitch = -0.05
            tHeadYaw = K.headYawMax * 0.4 * cursor.x
            tHeadRoll = 0.08 * e
            tYaw = 0.12 * sin(t * 1.4)
        }

        if sleeping {
            tSleep = 1
            tEye = 0.04
            tHeadPitch = K.sleepPitch
            tHeadRoll = K.sleepTilt
            tHeadYaw = 0.05
            tgx = 0; tgy = 0
            tAnimHead = 0.1; tAnimBody = 0
            tFlip = -0.12
        }

        // sitting: SitMotion (Brain/SitCarry.swift) owns the pose and the sit-down / stand-up transition; the head keeps
        // following the cursor. While a clip / reaction / agent alert plays the pose is only half deep so nothing stacks.
        let sitBusy = reactions.isPlaying || reacting || yawnT >= 0 || alertT >= 0 || agentBusy
        let prefsNow = PetPrefs.current
        sitPose = sitMotion.update(dt: dt, sitting: sitting, busy: sitBusy, reduceMotion: prefsNow.reduceMotion)
        // carry sway: damped pendulum on the drag velocity; off while the drag scene swings the body (no double sway)
        carrySway = carryPend.update(dt: dt, velX: Double(m.dragVelocity.dx), active: carried && !sceneOn, reduceMotion: prefsNow.reduceMotion)

        // ---- agent reactions (under poke / dizzy / drag, which override below)
        var rootYAdd = 0.0
        agentFlapHz = 0
        var tFlutter = 0.0
        let agentOK = !carried && !hopping && !reacting && yawnT < 0
        if agentOK {
            // AUTOMATIC REACTIONS (4/5): while a clip plays (waiting / celebrate / love / surprised ...) the built-in alert,
            // finished and error poses step aside so the two do not stack; they resume if no clip plays.
            let clipOn = reactions.isPlaying
            if alertT >= 0 && (!sleeping || alertT < K.alertStill) && !(clipOn && alertT >= K.alertLook) {
                let look = alertT < K.alertLook ? BrainMath.envelope(alertT, duration: K.alertLook, attack: 0.15, release: 0.35) : 0
                tEye = 1.08
                tHappy = 0
                tSquash = BrainMath.alertSquash(alertT)
                rootYAdd += 0.05 * sin(.pi * BrainMath.clamp(alertT / 0.4, 0, 1))
                tgx = cursor.x; tgy = cursor.y
                if sleeping { tHeadPitch = -0.05; tHeadRoll = 0; tAnimHead = 1 }
                tHeadYaw = BrainMath.lerp(tHeadYaw, BrainMath.clamp(cursor.x * 1.6, -1, 1) * 0.5, look)
                tHeadPitch = BrainMath.lerp(tHeadPitch, -0.12, look)
                tHeadRoll = 0.13 * (1 - look) * (cursor.x >= 0 ? 1 : -1)
                tFlip = BrainMath.lerp(0.4, 0.95, look)
                tFlap = 0.2 * look
                agentFlapHz = 6
                if !sleeping {
                    // expectant: occasional small flipper flutter
                    if alertT > K.alertLook {
                        nextFlutter -= dt
                        if flutterT < 0 && nextFlutter <= 0 { flutterT = 0; nextFlutter = 2.5 + random() * 2 }
                    }
                    if flutterT >= 0 {
                        flutterT += dt
                        if flutterT > 0.5 { flutterT = -1 } else {
                            let e = BrainMath.envelope(flutterT, duration: 0.5, attack: 0.08, release: 0.15)
                            tFlip += 0.25 * e; tFlap = 0.3 * e; agentFlapHz = 8
                        }
                    }
                }
            } else if finishedT >= 0 && !clipOn {
                let d = K.finishedDuration
                let env = BrainMath.envelope(finishedT, duration: d, attack: 0.15, release: 0.4)
                tHappy = 1
                tFlip = 0.55 * env + 0.1
                tFlap = 0.75 * env
                agentFlapHz = 4.5
                rootYAdd += 0.06 * env * abs(sin(2 * .pi * 1.6 * finishedT))
                tSquash = 0.05 * env * sin(2 * .pi * 3.2 * finishedT - 1.2)
                rollAdd += 0.07 * env * sin(2 * .pi * 2.4 * finishedT)
                headRollAdd += 0.06 * env * sin(2 * .pi * 2.4 * finishedT + 1)
                tHeadPitch = -0.1 * env
                tBeak = 0.12 * env
            } else if errorT >= 0 && !clipOn {
                let d = K.errorDuration
                let env = BrainMath.envelope(errorT, duration: d, attack: 0.25, release: 0.45)
                tEye = 1 - 0.38 * env
                tHappy = 0
                headYawAdd += 0.28 * BrainMath.shake(errorT, duration: d, cycles: 2, attack: 0.3, release: 0.5)
                tHeadPitch = 0.14 * env
                tFlip = -0.28 * env
                tSquash = -0.05 * env
                rootYAdd -= 0.02 * env
                tgx = cursor.x * 0.3; tgy = -0.2 * env
            } else if mood == .working && calmForGlance(m, walking: walking, carried: carried, sleeping: sleeping, sitting: sitting) {
                if glanceT < 0 && glanceTimer.update(dt: dt) { glanceT = 0; glanceSign = random() < 0.5 ? -1 : 1 }
                if glanceT >= 0 {
                    let e = BrainMath.envelope(glanceT, duration: K.glanceDuration, attack: 0.2, release: 0.3)
                    tHeadRoll = 0.1 * glanceSign * e
                    tHeadYaw = glanceSign * 0.3 * e
                    tgx = glanceSign * 0.7 * e; tgy = 0.1 * e
                }
            }
        }

        // reactions (override)
        if annoyedT >= 0 {
            let p = annoyedT / K.annoyedDuration
            let env = BrainMath.envelope(annoyedT, duration: K.annoyedDuration, attack: 0.05, release: 0.35)
            headYawAdd += 0.32 * env * sin(annoyedT * 2 * .pi * 5.5) * (1 - p * 0.5)
            tEye = 0.6
            tHappy = 0
            tSquash = -0.07 * env
            tFlip = 0.18 * env
            tHeadPitch = 0.06
            tgx = 0; tgy = -0.1
            tBeak = 0
        }
        if dizzyT >= 0 {
            let env = BrainMath.envelope(dizzyT, duration: K.dizzyDuration, attack: 0.2, release: 0.5)
            let w = dizzyT * 2 * .pi * 1.3
            headYawAdd += 0.3 * env * cos(w)
            headPitchAdd += 0.15 * env * sin(w)
            headRollAdd += 0.14 * env * sin(w + 1)
            rollAdd += 0.10 * env * sin(w * 0.5)
            tgx = cos(w) * 0.85; tgy = sin(w) * 0.85
            tEye = 0.5
            tHappy = 0
            tFlip = 0.3 * env
            tFlap = 0.18 * env
            tBeak = 0.1 * env
        }
        if wobbleT >= 0 {
            let env = BrainMath.envelope(wobbleT, duration: K.wobbleDuration, attack: 0.04, release: 0.5)
            let w = wobbleT * 2 * .pi * 2.6
            rollAdd += 0.17 * env * sin(w)
            headRollAdd += 0.12 * env * sin(w + 0.8)
            headPitchAdd += 0.08 * env * sin(w * 0.5)
            tgx = cos(w) * 0.7; tgy = sin(w) * 0.7
            tEye = min(tEye, 0.65)
            tFlip = max(tFlip, 0.35 * env)
            tHappy = 0
        }
        if yawnT >= 0 && !sleeping {
            let p = yawnT / K.yawnDuration
            let env = BrainMath.envelope(yawnT, duration: K.yawnDuration, attack: 0.5, release: 0.45)
            tFlip = 0.95 * env
            tFlap = 0.06 * env
            tBeak = 0.55 * env
            tHeadPitch = -0.28 * env
            tHeadRoll = 0.04
            tEye = 0.08 + 0.92 * (1 - env)
            tSquash = 0.07 * env
            tgx = 0; tgy = 0
            tHappy = p > 0.82 ? 1 : 0   // happy blink at the end
        }

        // micro behaviours
        if micro > 0 {
            switch microKind {
            case 0: // small flipper flap
                tFlip = max(tFlip, 0.7 * micro)
                tFlap = max(tFlap, 0.3 * micro)
                flapPhaseBoost = 7
            case 1: // happy wiggle
                rollAdd += 0.14 * micro * sin(microT * 2 * .pi * 3.2)
                headRollAdd += 0.1 * micro * sin(microT * 2 * .pi * 3.2 + 1.2)
                tHappy = max(tHappy, 0.9 * micro)
                tFlip = max(tFlip, 0.25 * micro)
            default: // look over the shoulder
                tHeadYaw = microSign * 0.5 * micro      // was 0.62 + body 0.28: near-profile, far eye clipped by the head
                tYaw = microSign * 0.18 * micro
                tgx = microSign * 0.8 * micro
                tHeadPitch = 0.04
            }
        }
        if micro == 0 { flapPhaseBoost = 0 }

        // ---- smoothing
        func s(_ v: inout Double, _ target: Double, _ rate: Double) { v = BrainMath.approach(v, target, rate: rate, dt: dt) }
        s(&yaw, tYaw, 7)
        s(&headYaw, tHeadYaw, 9); s(&headPitch, tHeadPitch, 9); s(&headRoll, tHeadRoll, 8)
        s(&gx, tgx, 16); s(&gy, tgy, 16)
        s(&flipRaise, tFlip, 10); s(&flapAmp, tFlap, 8); s(&dangle, tDangle, 10); s(&swayAmp, tSway, 6)
        s(&eyeScale, tEye, 22); s(&happy, tHappy, 18); s(&beak, tBeak, 14)
        s(&animHeadK, tAnimHead, 6); s(&animBodyK, tAnimBody, 6); s(&sleepW, tSleep, 3)
        s(&squashBase, tSquash, 22)

        // landing squash (spring, not smoothed further)
        if landT >= 0 { squashAdd += BrainMath.landingSquash(amp: landAmp, t: landT) }

        // ---- compose
        let tr = animator.transforms
        let breath = max(sleepW, sitPose.breath * 0.8) * K.breathAmp * sin(t * 2 * .pi * (sitPose.depth > 0.5 ? 0.2 : K.breathHz))
        let sq = squashBase + squashAdd + rx.squash + sitPose.squash

        func np(_ x: PenguinNodeTransform) -> NodePose { NodePose(position: x.position, rotation: x.rotation, scale: x.scale) }

        var root = np(tr.root)
        let sway = swayAmp * sin(t * 2.2) + rollAdd + carrySway
        root.rotation.y = Float(yaw)
        root.rotation.z += Float(sway)
        // COUPLE personality on the walk cycle: waddle sway + per-step lift, faded with the walk blend (neutral adds exactly 0)
        let cw = CouplePersonality.walkCos(stepPhase: animator.walkStepPhase)
        persWalkW = BrainMath.approach(persWalkW, walking ? 1 : 0, rate: 8, dt: dt)
        root.rotation.z += Float(personality.extraWaddleRoll(c: cw) * persWalkW)
        root.position.y += Float(personality.extraStepLift(c: cw) * persWalkW)
        root.position.y += Float(rootYAdd - sitPose.drop)
        root.rotation.x += Float(sitPose.lean + rx.bodyLean)
        root.rotation.z += Float(rx.rootRoll)
        root.rotation.y += Float(rx.rootYaw)
        root.position.x += Float(rx.rootX)
        root.position.y += Float(rx.rootY)
        root.scale *= Float(rx.rootScale)
        root.scale.x *= Float(rx.rootWidth)
        renderer.pose["root"] = root

        var body = np(tr.body)
        let sy = 1 + (Double(body.scale.y) - 1) * animBodyK + breath
        let sxz = 1 + (Double(body.scale.x) - 1) * animBodyK - breath * 0.5
        body.scale = SIMD3(Float(sxz * (1 - sq * 0.5)), Float(sy * (1 + sq)), Float(sxz * (1 - sq * 0.5)))
        renderer.pose["body"] = body

        var head = np(tr.head)
        // COUPLE: resting head tilt, fades out while walking / asleep / carried / sitting
        persTiltW = BrainMath.approach(persTiltW, (walking || sleeping || carried) ? 0 : 1, rate: 5, dt: dt)
        let persTilt = personality.headTilt * persTiltW
        head.rotation = SIMD3(
            Float(Double(head.rotation.x) * animHeadK + headPitch + headPitchAdd + rx.headPitch + sitPose.headPitch),
            Float(Double(head.rotation.y) * animHeadK + headYaw + headYawAdd + rx.headYaw),
            Float(Double(head.rotation.z) * animHeadK + headRoll + headRollAdd + rx.headRoll + persTilt))
        renderer.pose["head"] = head

        let flapW = (agentFlapHz > 0 ? agentFlapHz : flapPhaseBoost > 0 ? flapPhaseBoost : (carried ? 13 : (hopping ? 9 : 5))) * 2 * .pi
        let flap = flapAmp * sin(t * flapW)
        var fl = np(tr.flipperL), fr = np(tr.flipperR)
        fl.rotation.z += Float(flipRaise + flap * 0.6 - 0.35 * Double(PenguinRenderer.flipperRest) * sitPose.flipperSettle)
        fr.rotation.z -= Float(flipRaise + flap * 0.6 - 0.35 * Double(PenguinRenderer.flipperRest) * sitPose.flipperSettle)
        fl.rotation.x += Float(flap * 0.5)
        fr.rotation.x += Float(flap * 0.5)
        fl.rotation.z += Float(rx.flipperRaiseL); fr.rotation.z -= Float(rx.flipperRaiseR)
        fl.rotation.x += Float(rx.flipperSwingL); fr.rotation.x += Float(rx.flipperSwingR)
        renderer.pose["flipper_L"] = fl; renderer.pose["flipper_R"] = fr

        var ftL = np(tr.footL), ftR = np(tr.footR)
        let dang = dangle * (1 + 0.25 * sin(t * 6))
        let dang2 = dangle * (1 + 0.25 * sin(t * 6 + 1.7))
        ftL.rotation.x += Float(dang + sitPose.feetRot); ftR.rotation.x += Float(dang2 + sitPose.feetRot)
        ftL.position.y += Float(dangle * 0.06 + rx.feetLiftL); ftR.position.y += Float(dangle * 0.06 + rx.feetLiftR)
        ftL.rotation.x += Float(rx.feetRotL); ftR.rotation.x += Float(rx.feetRotR)
        renderer.pose["foot_L"] = ftL; renderer.pose["foot_R"] = ftR

        var bk = np(tr.beakLower)
        bk.rotation.x = Float(Double(tr.beakLower.rotation.x) + beak + rx.beakOpen)
        renderer.pose["beak_lower"] = bk

        // eyes
        let blinkOpen = blink.update(dt: dt * personality.blinkClock)   // COUPLE: blink rate (1 = unchanged)
        let animHappy = animator.pose.happyEyes
        let happyFinal = BrainMath.clamp(max(happy, animHappy, rx.happyEyes), 0, 1)
        renderer.happyEyes = Float(happyFinal)
        let faceClosed = BrainMath.clamp(max(rx.squeeze, rx.lineEyes), 0, 1)
        let open = min(eyeScale * rx.eyeOpen * sitPose.eyeOpen, 1.15) * (sleeping ? 1 : blinkOpen) * (1 - happyFinal) * (faceClosed > 0.02 ? 0 : 1)
        renderer.browL = Float(rx.browL); renderer.browR = Float(rx.browR); renderer.browLift = Float(rx.browLift)
        renderer.squeeze = Float(rx.squeeze); renderer.lineEyes = Float(rx.lineEyes)
        renderer.tongue = Float(rx.tongue); renderer.tear = Float(rx.tear)
        renderer.blush = Float(rx.blush); renderer.lidDroop = Float(rx.lidDroop)
        renderer.eyeOpen = Float(max(0, open))
        renderer.gaze = SIMD2(Float(BrainMath.clamp(gx + rx.gazeX, -1, 1)), Float(BrainMath.clamp(gy + rx.gazeY, -1, 1)))
        renderer.shadow = true
        renderer.sprites = rx.sprites
        effects?.finishFrame(renderer: renderer)
    }

    private var flapPhaseBoost = 0.0
    private var persWalkW = 0.0, persTiltW = 0.0   // couple personality blend weights

    /// Lab / test hook: start one idle micro behaviour now (0 = flipper flap, 1 = happy wiggle, 2 = look over the shoulder).
    func debugStartMicro(kind: Int, sign: Double) {
        microKind = min(max(kind, 0), 2); microSign = sign < 0 ? -1 : 1
        microDur = [0.9, 1.2, 2.2][microKind]; microT = 0
    }

    private func calmForGlance(_ m: PetMotion, walking: Bool, carried: Bool, sleeping: Bool, sitting: Bool) -> Bool {
        !walking && !carried && !sleeping && !m.lookingAround
    }
}
