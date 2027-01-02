import AppKit
import QuartzCore

/// Runs the couple's visits: every few minutes one pet walks over to the other's screen, they play a greeting, 1-3 story
/// scenes (CoupleEpisodes) or plain cuddles, a goodbye, then the visitor walks home. It only steers the pets
/// (PetController's `couple*` API); each pet still animates itself. Any interruption (drag, throw, sleep, card open,
/// display change, couple off) ends the visit, calms her down and sends the visitor home.
@MainActor
final class CoupleDirector {
    static let shared = CoupleDirector()
    private init() { mood = Self.loadMood() }

    private enum Phase {
        case idle
        case toEdge, crossing, approach
        /// One screen: the visitor just strolls away again.
        case parting
        /// Side by side on the host's screen: the step queue runs.
        case running
        /// Screen turn: walking to the far wall, then shoving it.
        case toWall, turning
        case backToEdge, crossingHome
        case recover
    }

    private enum Stage { case greeting, slots, goodbye }

    /// One running step (a `CoupleStepKind` plus its bookkeeping).
    private struct StepRun {
        var kind: CoupleStepKind
        var start: Double
        var end: Double
        var runDir: CGFloat = 1
        var mover: CoupleRole?
        var lastTarget = 0.0
        var lastIssue = 0.0
        var playing = false
    }

    private struct Plan {
        var slots: [CoupleSlot]
        var forced: CoupleEpisode?
        var comfort = false
        var brief = false
        var visitor: CoupleRole?
        /// Just one throw, no greeting.
        var tossOnly = false
        /// Rotate the host's screen to this angle instead of playing scenes.
        var turn: (display: CGDirectDisplayID, degrees: Int)?
    }

    private weak var primary: PetController?
    private weak var partner: PetController?
    private var timer: Timer?
    private var phase: Phase = .idle
    private var phaseStart = 0.0
    private var nextVisit = 0.0
    private var visitStart = 0.0

    private var visitor: PetController?
    private var host: PetController?
    /// +1 = the host's screen is to the right of the visitor's home screen.
    private var outDir: CGFloat = 1
    /// Screen turn: which wall gets shoved.
    private var wallDir: CGFloat = 1

    // Episode runner state.
    private var plan = Plan(slots: [])
    private var stage: Stage = .greeting
    private var slots: [CoupleSlot] = []
    private var queue: [CoupleStepKind] = []
    private var cur: StepRun?
    private var lastSceneID: String?
    /// Panel read-outs: the scene that played last and the seconds until the next visit (0 = not scheduled / visiting).
    var lastScenePlayed: String? { lastSceneID }
    var secondsToNextVisit: Double { phase == .idle ? max(0, nextVisit - CACurrentMediaTime()) : 0 }
    private var lastSceneKind: CoupleSceneKind?
    private var lastLeaver: CoupleRole?
    private var pendingComfort: (at: Double, until: Double)?
    private var lastMoodSave = 0.0

    /// Her anger and the couple's affinity (persisted).
    private(set) var mood: CoupleMood
    private var isVisiting: Bool { if case .idle = phase { return false } else { return true } }
    /// True while a visit runs (the pets are steered).
    var isBusy: Bool { isVisiting }
    /// The id of the scene being played (panel / debugging).
    private(set) var currentSceneID: String?

    // MARK: Mood persistence

    private static func loadMood() -> CoupleMood {
        let d = UserDefaults.standard
        var m = CoupleMood()
        m.anger = d.double(forKey: "pengu.couple.anger")
        m.affinity = d.object(forKey: "pengu.couple.affinity") as? Double ?? 0.3
        m.stamp = d.double(forKey: "pengu.couple.moodStamp")
        m.day = d.integer(forKey: "pengu.couple.affinityDay")
        m.advance(to: Date().timeIntervalSince1970)
        return m
    }

    private func saveMood() {
        let d = UserDefaults.standard
        d.set(mood.anger, forKey: "pengu.couple.anger")
        d.set(mood.affinity, forKey: "pengu.couple.affinity")
        d.set(mood.stamp, forKey: "pengu.couple.moodStamp")
        d.set(mood.day, forKey: "pengu.couple.affinityDay")
        lastMoodSave = CACurrentMediaTime()
    }

    func note(_ e: CoupleEvent) { mood.add(e); saveMood() }

    // MARK: Wiring (called by PetController)

    func attach(primary p: PetController?, partner q: PetController?) {
        primary = p
        partner = q
        guard p != nil, q != nil else { stop(); return }
        if timer == nil {
            rescheduleNext()
            let t = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            t.tolerance = 0.03
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
    }

    private func stop() {
        abortVisit()
        pendingComfort = nil
        timer?.invalidate()
        timer = nil
    }

    func rescheduleNext() {
        let f = primary?.coupleFrequency ?? .normal
        let base = CoupleLogic.nextVisitDelay(f, roll: Double.random(in: 0..<1))
        nextVisit = CACurrentMediaTime() + base * mood.visitDelayFactor
    }

    /// Ends a running visit at once: the visitor is put back on its home screen, both pets are free again, she cools off.
    func abortVisit() {
        guard isVisiting else { return }
        mood.calmAfterAbort(); saveMood()
        visitor?.coupleSnapHome()
        finish()
    }

    @discardableResult
    func startVisitNow() -> Bool { begin(Plan(slots: makeSlots()), force: true) }

    /// Plays one catalogue scene now (greeting, the scene, goodbye). Raises her anger to the scene's minimum so fights work.
    @discardableResult
    func playNow(_ id: String) -> Bool {
        guard !isVisiting, let ep = CoupleEpisodes.named(id) else { return false }
        return begin(Plan(slots: [.scene], forced: ep), force: true)
    }

    /// The partner comforts after an error: a visit starts within `delay` seconds (when nothing is in the way).
    func startComfortVisit(after delay: Double = 7) {
        guard primary?.coupleEnabled == true, !isVisiting else { return }
        let now = CACurrentMediaTime()
        pendingComfort = (now + delay, now + delay + 20)
    }

    // MARK: Throwing

    private var lastThrown: String?
    /// True from the moment she launches him until the step ends: his flight is not an interruption.
    private var launched = false

    /// Her next throw: usually an object, now and then him.
    private func throwStep(himAllowed: Bool = true) -> CoupleStepKind {
        if himAllowed, Double.random(in: 0..<1) < 0.22 { return .launch(gap: 60) }
        let t = ThrowClips.random(avoid: lastThrown)
        lastThrown = t.item
        return .toss(her: t.her, him: t.him, gap: CGFloat(ThrowKit.gap))
    }

    /// A throw asked for by hand that has not happened yet; dropped after this time.
    private var throwWantedUntil = 0.0

    /// "Throw now" (menu, Couple page). If they are busy (mid-visit, a card open, still hopping about) it happens as soon as they can.
    func throwNow() {
        throwWantedUntil = CACurrentMediaTime() + 30
        if !isVisiting { startThrowVisit() }
    }

    /// A short visit with one throw.
    private func startThrowVisit() {
        var p = Plan(slots: [])
        p.tossOnly = true
        p.visitor = .her
        if begin(p, force: true) { throwWantedUntil = 0 }
    }

    // MARK: Screen turn

    private var screenTurnedAt = -Double.infinity
    /// True right after the routine rotated a screen: that display change must not abort the visit.
    var isTurningScreen: Bool { CACurrentMediaTime() - screenTurnedAt < 5 }

    /// The penguin from the other screen walks over and turns `display`. When no visit can start (one penguin, couple
    /// off, a pet being dragged, a card open) the screen is turned straight away.
    func turnScreen(_ display: CGDirectDisplayID, to degrees: Int) {
        guard ScreenRotator.angle(display) != degrees else { return }
        abortVisit()
        primary?.wakeUp()
        var plan = Plan(slots: [])
        plan.turn = (display, degrees)
        if !begin(plan, force: true) { ScreenRotator.set(degrees, on: display) }
    }

    /// The push clip is playing: rotate at its third heave, then go home.
    private func turnTick(_ v: PetController, _ h: PetController, _ elapsed: Double) {
        if let t = plan.turn, elapsed >= ScreenTurnPushReaction.turnAt {
            plan.turn = nil
            screenTurnedAt = CACurrentMediaTime()
            ScreenRotator.set(t.degrees, on: t.display)
        }
        if elapsed >= ScreenTurnPushReaction.duration + 0.2 { leave(v, h) }
    }

    // MARK: Triggers (reactions to the user)

    /// Applies the couple's reaction to something the user (or the agents) did. Uses `CoupleReactionLogic`.
    func trigger(_ t: CoupleTrigger) {
        guard primary?.coupleEnabled == true, let a = primary, let b = partner else { return }
        var together = false
        if case .running = phase { together = true }
        let p = CoupleReactionLogic.plan(t, together: together, roll: Double.random(in: 0..<1))
        if p.angerDelta != 0 { mood.bumpAnger(p.angerDelta) }
        if let e = p.event { mood.add(e) }
        saveMood()
        if together {
            queue.insert(contentsOf: p.togetherSteps, at: 0)
            return
        }
        if isVisiting { return }
        let pets = [a, b]
        func petFor(_ r: CoupleRole) -> PetController? { pets.first { $0.coupleRole == r } }
        if !p.himClips.isEmpty || !p.herClips.isEmpty {
            // She reacts first, he a beat later (or the other way round for the second one).
            let first = petFor(.her), second = petFor(.him)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { first?.coupleReact(p.herClips) } }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1 + max(0.3, p.clipDelay)) { MainActor.assumeIsolated { second?.coupleReact(p.himClips) } }
        }
        if let d = p.comfortDelay { startComfortVisit(after: d) }
        if p.runToHer, CACurrentMediaTime() - lastRunToHer > 60, primary?.coupleEnabled == true {
            lastRunToHer = CACurrentMediaTime()
            _ = begin(Plan(slots: [.classic], brief: true, visitor: .him), force: false)
        }
        if let id = p.jealousScene, CoupleEpisodes.named(id) != nil { _ = playNow(id) }
    }
    private var lastRunToHer = 0.0

    // MARK: Loop

    private func tick() {
        guard let a = primary, let b = partner else { return }
        let now = CACurrentMediaTime()
        guard primary?.coupleEnabled == true else { abortVisit(); return }
        let wall = Date().timeIntervalSince1970
        let before = mood.anger
        mood.advance(to: wall)
        if mood.anger != before, now - lastMoodSave > 20 { saveMood() }

        if case .idle = phase {
            if now < throwWantedUntil { startThrowVisit(); return }
            if let c = pendingComfort {
                if now > c.until { pendingComfort = nil }
                else if now >= c.at, begin(Plan(slots: [.scene], comfort: true, visitor: .him), force: false) { pendingComfort = nil }
                return
            }
            if now >= nextVisit {
                if !begin(Plan(slots: makeSlots()), force: false) { nextVisit = now + 8 }   // not a good moment: look again soon
            }
            return
        }
        guard let v = visitor, let h = host, let vs = v.coupleSnapshot, let hs = h.coupleSnapshot else { abortVisit(); return }
        _ = (a, b)

        if case .recover = phase { recover(v, vs, h); return }
        if (vs.interrupted && !(launched && vs.flying)) || (hs.interrupted && !(launched && hs.flying)) { startRecover(); return }
        if now - visitStart > 600 { startRecover(); return }

        switch phase {
        case .toEdge:
            if now - phaseStart > 40 { startRecover(); return }
            if !vs.walking, now - phaseStart > 0.3 { cross(v, h, vs, hs) }
        case .crossing:
            if now - phaseStart > 40 { startRecover(); return }
            if !vs.traveling, now - phaseStart > 0.3 { arrive(v, h, hs) }
        case .parting:
            if now - phaseStart > 40 || (!vs.walking && now - phaseStart > 0.3) { completeVisit() }
        case .toWall:
            if now - phaseStart > 60 { startRecover(); return }
            if !vs.walking, now - phaseStart > 0.15 {
                v.coupleFace(wallDir)
                v.couplePlay(wallDir > 0 ? ScreenTurnPushReaction.name : ScreenTurnPushReaction.name + "-l")
                h.couplePlay(wallDir > 0 ? ScreenTurnWatchReaction.name : ScreenTurnWatchReaction.name + "-l")
                go(.turning)
            }
        case .turning:
            turnTick(v, h, now - phaseStart)
        case .approach:
            if now - phaseStart > 40 { startRecover(); return }
            if !vs.walking, now - phaseStart > 0.3 { startActs(v, h) }
        case .running:
            if vs.display != hs.display { startRecover(); return }
            run(v, h, vs, hs, now)
        case .backToEdge:
            if now - phaseStart > 40 { startRecover(); return }
            if !vs.walking, now - phaseStart > 0.3 { crossHome(v, vs) }
        case .crossingHome:
            if now - phaseStart > 40 { startRecover(); return }
            if !vs.traveling, now - phaseStart > 0.3 { completeVisit() }
        default: break
        }
    }

    // MARK: Visit start

    private func go(_ p: Phase) { phase = p; phaseStart = CACurrentMediaTime() }

    private func makeSlots() -> [CoupleSlot] {
        let f = primary?.coupleScenes ?? .sometimes
        let len = primary?.coupleVisitLength ?? .normal
        let rolls = (0..<5).map { _ in Double.random(in: 0..<1) }
        var s = CoupleLogic.planSlots(frequency: f, length: len, rolls: rolls)
        // With no scenes in the catalogue yet, every slot is a plain cuddle.
        if CoupleEpisodes.all.isEmpty { s = s.map { _ in .classic } }
        return s
    }

    private func begin(_ p: Plan, force: Bool) -> Bool {
        guard !isVisiting, let a = primary, let b = partner, a.coupleEnabled,
              let sa = a.coupleSnapshot, let sb = b.coupleSnapshot, sa.ready, sb.ready,
              let da = sa.display, let db = sb.display, sa.home == da, sb.home == db,
              p.turn == nil || p.turn?.display == da || p.turn?.display == db,
              da != db || a.coupleSingleScreen,
              a.coupleRole != nil, b.coupleRole != nil,
              let scrA = PetController.screen(forDisplay: da), let scrB = PetController.screen(forDisplay: db) else { return false }
        var v = Bool.random() ? a : b
        if let r = p.visitor, let pick = [a, b].first(where: { $0.coupleRole == r }) { v = pick }
        if let t = p.turn { v = da == t.display ? b : a }   // the one from the other screen does the pushing
        let h = v === a ? b : a
        let vScr = v === a ? scrA : scrB, hScr = v === a ? scrB : scrA
        let sameScreen = da == db
        let vx = (v === a ? sa : sb).x, hx = (v === a ? sb : sa).x
        outDir = (sameScreen ? hx >= vx : hScr.frame.midX >= vScr.frame.midX) ? 1 : -1
        visitor = v; host = h
        plan = p
        slots = p.slots
        queue = []
        cur = nil
        stage = .greeting
        currentSceneID = nil
        lastLeaver = nil
        visitStart = CACurrentMediaTime()
        if let f = p.forced { mood.anger = max(mood.anger, f.angerRange.lowerBound); saveMood() }
        v.coupleBegin(); h.coupleBegin()
        h.coupleFace(-outDir)
        guard let vs = v.coupleSnapshot else { finish(); return false }
        v.coupleFace(outDir)
        if sameScreen {   // nothing to cross
            guard let hs = h.coupleSnapshot else { finish(); return false }
            arrive(v, h, hs)
        } else {
            v.coupleWalk(toX: outDir > 0 ? vs.range.upperBound : vs.range.lowerBound, speedFactor: p.turn == nil ? 1 : 7)
            go(.toEdge)
        }
        return true
    }

    private func cross(_ v: PetController, _ h: PetController, _ vs: PetController.CoupleSnapshot, _ hs: PetController.CoupleSnapshot) {
        guard let id = hs.display, let hScr = PetController.screen(forDisplay: id) else { startRecover(); return }
        let tx = outDir > 0 ? hs.range.lowerBound : hs.range.upperBound
        v.coupleTravel(to: hScr, x: tx)
        go(.crossing)
    }

    /// The visitor is on the host's screen: go to it, or (screen turn) to the far wall.
    private func arrive(_ v: PetController, _ h: PetController, _ hs: PetController.CoupleSnapshot) {
        guard plan.turn != nil else { approach(v, h, hs); return }
        // Shove the nearest wall: after crossing screens the visitor is already standing at one.
        let x = v.coupleCurrentX
        wallDir = x > (hs.range.lowerBound + hs.range.upperBound) / 2 ? 1 : -1
        h.coupleFace(wallDir)
        v.coupleFace(wallDir)
        v.coupleWalk(toX: wallDir > 0 ? hs.range.upperBound : hs.range.lowerBound, speedFactor: 7)
        go(.toWall)
    }

    private func approach(_ v: PetController, _ h: PetController, _ hs: PetController.CoupleSnapshot) {
        let gap = CoupleLogic.sideGap(panelWidth: hs.panelWidth)
        // The visitor arrives from `-outDir` side of the host screen, so it prefers the host's side facing there.
        let spot = CoupleLogic.meetSpot(hostX: hs.x, range: hs.range, gap: gap, preferRight: outDir < 0)
        h.coupleFace(spot.visitorOnRight ? 1 : -1)
        v.coupleFace(spot.visitorOnRight ? -1 : 1)
        v.coupleWalk(toX: spot.x)
        go(.approach)
    }

    private func startActs(_ v: PetController, _ h: PetController) {
        faceEachOther(v, h)
        go(.running)
    }

    // MARK: Episode runner

    private func faceEachOther(_ v: PetController, _ h: PetController) {
        let vx = v.coupleCurrentX, hx = h.coupleCurrentX
        let vOnRight = vx >= hx
        h.coupleFace(vOnRight ? 1 : -1)
        v.coupleFace(vOnRight ? -1 : 1)
    }

    private func pet(_ r: CoupleRole, _ v: PetController, _ h: PetController) -> PetController {
        v.coupleRole == r ? v : h
    }

    /// Steps of the next slot / greeting / goodbye; empty = the visit is over.
    private func refill() {
        switch stage {
        case .greeting:
            stage = .slots
            if plan.tossOnly { queue = [throwStep()]; return }
            let g = CoupleLogic.pickGreeting(CoupleEpisodes.all, roll: Double.random(in: 0..<1))
            if plan.comfort { queue = [.play(base: "couple-worried", seconds: 2.0)] }
            else { queue = g?.steps ?? [.play(base: CoupleLogic.meetClip, seconds: 2.6)] }
            if primary?.coupleThrows == true, !plan.comfort, !plan.brief, plan.forced == nil {
                queue.append(throwStep(himAllowed: primary?.coupleCardOpen != true))
            }
            currentSceneID = g?.id
        case .slots:
            if slots.isEmpty { stage = .goodbye; refill(); return }
            let slot = slots.removeFirst()
            queue = steps(for: slot)
        case .goodbye:
            if plan.comfort { mood.bumpAnger(-0.3); saveMood() }
            if plan.brief { mood.bumpAnger(-0.1) }
            queue = [.play(base: CoupleLogic.waveClip, seconds: 2.4)]
            stage = .goodbye
            plan.slots = []
            goodbyeQueued = true
        }
    }
    private var goodbyeQueued = false

    private func steps(for slot: CoupleSlot) -> [CoupleStepKind] {
        func classic() -> [CoupleStepKind] {
            currentSceneID = nil
            return CoupleLogic.classicSteps(roll: Double.random(in: 0..<1), roll2: Double.random(in: 0..<1))
        }
        if slot == .classic { return classic() }
        var ep: CoupleEpisode?
        if let f = plan.forced { ep = f; plan.forced = nil }
        else {
            let hammerOk = (primary?.coupleHammer ?? true) && primary?.coupleCardOpen != true
            let hour = Calendar.current.component(.hour, from: Date())
            let force: CoupleSceneKind? = plan.comfort ? .makeUp : (lastSceneKind == .fight ? .makeUp : nil)
            ep = CoupleLogic.pickEpisode(CoupleSceneSettings.pool(CoupleEpisodes.all), anger: mood.anger, hammerOn: hammerOk, lastID: lastSceneID,
                                         lastKind: lastSceneKind, forceKind: force, ignoreAnger: plan.comfort, hour: hour,
                                         familyRoll: Double.random(in: 0..<1), sceneRoll: Double.random(in: 0..<1))
        }
        guard let e = ep else { return classic() }
        lastSceneID = e.id
        lastSceneKind = e.kind
        currentSceneID = e.id
        mood.add(.hug); saveMood()
        // A fight always gets its make-up, even in a short visit.
        if e.kind == .fight, slots.isEmpty { slots.append(.scene) }
        return e.steps
    }

    private func run(_ v: PetController, _ h: PetController, _ vs: PetController.CoupleSnapshot, _ hs: PetController.CoupleSnapshot, _ now: Double) {
        applyOrder(v, h)
        if cur == nil {
            if now < throwWantedUntil { queue.insert(throwStep(), at: 0); throwWantedUntil = 0 }
            var tries = 0
            while queue.isEmpty {
                tries += 1
                if goodbyeQueued || tries > 6 { goodbyeQueued = false; leave(v, h); return }
                refill()
            }
            let kind = queue.removeFirst()
            cur = StepRun(kind: kind, start: now, end: now)
            startStep(v, h, vs, hs, now)
            if cur == nil { return }
        }
        guard var s = cur else { return }
        defer { if cur != nil { cur = s } }
        let limit = max(s.end - s.start, 15) + 15
        var done = now - s.start > limit
        switch s.kind {
        case .play, .wait, .sit:
            done = done || now >= s.end
        case .playAt(let base, let seconds, _):
            if !s.playing, now - s.start > 0.4, !vs.walking, !hs.walking || now - s.start > 4 {
                s.playing = true
                faceEachOther(v, h)
                s.end = now + (startPlay(base, v, h) ? seconds + 0.25 : 0.4)
            }
            done = done || (s.playing && now >= s.end)
        case .toss(let her, let him, _):
            if !s.playing, now - s.start > 0.4, !vs.walking, !hs.walking || now - s.start > 4 {
                s.playing = true
                faceEachOther(v, h)
                playPair(her: her, him: him, v, h)
                s.end = now + ThrowKit.duration + 0.25
            }
            done = done || (s.playing && now >= s.end)
        case .launch:
            if !s.playing, now - s.start > 0.4, !vs.walking, !hs.walking || now - s.start > 4 {
                s.playing = true
                faceEachOther(v, h)
                playPair(her: ThrowHimHer.name, him: ThrowHimHim.name, v, h)
                s.lastIssue = now
                s.end = now + ThrowHimHer.duration
            }
            if s.playing, s.mover == nil, now - s.lastIssue >= ThrowHimHer.launchAt {
                let him = pet(.him, v, h), her = pet(.her, v, h)
                let away: CGFloat = him.coupleCurrentX >= her.coupleCurrentX ? 1 : -1
                launched = true
                s.mover = .him
                him.coupleLaunch(vx: away * .random(in: 380...680), vy: .random(in: 480...760))
            }
            done = done || (s.mover != nil && now >= s.end && !(pet(.him, v, h).coupleSnapshot?.flying ?? false))
        case .walkTogether:
            done = done || (now - s.start > 0.3 && !vs.walking && !hs.walking)
        case .chase(let chaser, _):
            if now >= s.end { done = true }
            else if now - s.lastIssue > 0.2 { chaseTick(&s, chaser, v, h, vs, hs, now) }
        case .follow(let leader, _):
            if now >= s.end { done = true }
            else if now - s.lastIssue > 0.2 { followTick(&s, leader, v, h, vs, hs, now) }
        case .leaveAlone, .regroup:
            let mover = s.mover.map { pet($0, v, h) }
            let moving = mover?.coupleSnapshot?.walking ?? false
            done = done || (now - s.start > 0.3 && !moving)
        case .anger:
            done = true
        }
        if done { endStep(s.kind, v, h) }
    }

    /// Starts the clip named `base` on both pets (each its own `-him` / `-her` / plain variant, mirrored for the left side).
    private func startPlay(_ base: String, _ v: PetController, _ h: PetController) -> Bool {
        var played = false
        for p in [v, h] {
            guard let r = p.coupleRole else { continue }
            let other = p === v ? h : v
            if let n = CoupleLogic.resolveClip(base, role: r, exists: { ReactionCatalog.named($0) != nil }) {
                let partnerOnRight = other.coupleCurrentX > p.coupleCurrentX
                let name = CoupleLogic.clipName(n, partnerOnRight: partnerOnRight)
                p.couplePlay(ReactionCatalog.named(name) != nil ? name : n)
                played = true
            }
        }
        if base.contains("hug") { mood.add(.hug); saveMood() }
        return played
    }

    /// Each one plays their own named clip, mirrored when the partner stands on the left.
    private func playPair(her: String, him: String, _ v: PetController, _ h: PetController) {
        for p in [v, h] {
            let other = p === v ? h : v
            let base = p.coupleRole == .her ? her : him
            let name = CoupleLogic.clipName(base, partnerOnRight: other.coupleCurrentX > p.coupleCurrentX)
            p.couplePlay(ReactionCatalog.named(name) != nil ? name : base)
        }
    }

    /// Per-beat window order: a clip's `inFront` flag puts its penguin's window above the partner's (same rule as the previews).
    private func applyOrder(_ v: PetController, _ h: PetController) {
        guard let him = v.coupleRole == .him ? v : (h.coupleRole == .him ? h : nil), let her = him === v ? h : v as PetController? else { return }
        let hf = him.coupleFrontRequest, rf = her.coupleFrontRequest
        if hf == nil && rf == nil { return }
        if hf == true || rf == false { him.coupleOrder(above: her) } else { her.coupleOrder(above: him) }
    }

    private func endStep(_ kind: CoupleStepKind, _ v: PetController, _ h: PetController) {
        launched = false
        switch kind {
        case .chase, .follow:
            v.coupleStop(); h.coupleStop()
        default: break
        }
        faceEachOther(v, h)
        cur = nil
    }

    private func startStep(_ v: PetController, _ h: PetController, _ vs: PetController.CoupleSnapshot, _ hs: PetController.CoupleSnapshot, _ now: Double) {
        guard var s = cur else { return }
        defer { cur = s }
        let range = hs.range, pw = hs.panelWidth
        func x(_ r: CoupleRole) -> CGFloat { pet(r, v, h).coupleCurrentX }
        switch s.kind {
        case .play(let base, let seconds):
            faceEachOther(v, h)
            s.end = now + (startPlay(base, v, h) ? seconds + 0.25 : 0.4)
        case .playAt(_, _, let gap), .toss(_, _, let gap), .launch(let gap):
            let pair = [v, h].sorted { $0.coupleCurrentX < $1.coupleCurrentX }
            let mid = (pair[0].coupleCurrentX + pair[1].coupleCurrentX) / 2
            var l = mid - gap / 2, r = mid + gap / 2
            if l < range.lowerBound { r += range.lowerBound - l; l = range.lowerBound }
            if r > range.upperBound { l -= r - range.upperBound; r = range.upperBound }
            if abs((pair[1].coupleCurrentX - pair[0].coupleCurrentX) - gap) > 4 {
                pair[0].coupleWalk(toX: l); pair[1].coupleWalk(toX: r)
            }
            faceEachOther(v, h)
            s.end = now + 8
        case .walkTogether(let distance):
            let vRight = vs.x >= hs.x
            let leftX = vRight ? hs.x : vs.x, rightX = vRight ? vs.x : hs.x
            let t = CoupleLogic.walkTargets(leftX: leftX, rightX: rightX, range: range, distance: distance * v.coupleWalkSpeed / 48)
            h.coupleWalk(toX: vRight ? t.left : t.right)
            v.coupleWalk(toX: vRight ? t.right : t.left)
            s.end = now + 12
        case .chase(let chaser, let seconds):
            let other = chaser.other
            s.runDir = x(other) >= x(chaser) ? 1 : -1
            s.end = now + seconds
            s.lastIssue = 0
        case .follow(let leader, let seconds):
            let follower = leader.other
            let away: CGFloat = x(leader) >= x(follower) ? 1 : -1
            let room: (CGFloat) -> CGFloat = { d in d > 0 ? range.upperBound - x(leader) : x(leader) - range.lowerBound }
            s.runDir = room(away) >= pw * 1.5 ? away : (room(-away) > room(away) ? -away : away)
            s.end = now + seconds
            s.lastIssue = 0
        case .leaveAlone(let who, let distance):
            let me = pet(who, v, h), you = pet(who.other, v, h)
            let away: CGFloat = me.coupleCurrentX >= you.coupleCurrentX ? 1 : -1
            let room: (CGFloat) -> CGFloat = { d in d > 0 ? range.upperBound - me.coupleCurrentX : me.coupleCurrentX - range.lowerBound }
            let dir = room(away) >= distance * 0.5 ? away : -away
            let d = min(distance, max(0, room(dir)))
            me.coupleFace(dir)
            me.coupleWalk(toX: me.coupleCurrentX + dir * d, speedFactor: 1.4)
            you.coupleFace(-dir)
            s.mover = who
            lastLeaver = who
            s.end = now + 12
        case .regroup:
            let mover = lastLeaver ?? v.coupleRole ?? .him
            let me = pet(mover, v, h), you = pet(mover.other, v, h)
            let gap = CoupleLogic.sideGap(panelWidth: pw)
            if abs(me.coupleCurrentX - you.coupleCurrentX) <= gap * 1.2 {
                s.mover = nil
                s.end = now
            } else {
                let spot = CoupleLogic.meetSpot(hostX: you.coupleCurrentX, range: range, gap: gap, preferRight: me.coupleCurrentX > you.coupleCurrentX)
                me.coupleFace(spot.visitorOnRight ? -1 : 1)
                me.coupleWalk(toX: spot.x, speedFactor: 1.3)
                you.coupleFace(spot.visitorOnRight ? 1 : -1)
                s.mover = mover
            }
            lastLeaver = nil
            s.end = now + 12
        case .sit(let seconds):
            v.coupleSit(); h.coupleSit()
            faceEachOther(v, h)
            s.end = now + seconds
        case .wait(let seconds):
            faceEachOther(v, h)
            s.end = now + seconds
        case .anger(let delta):
            mood.bumpAnger(delta); saveMood()
            s.end = now
        }
    }

    /// Chase: the runner flees along the floor (bounces back at the screen edge), the chaser follows at ~2x walk speed.
    private func chaseTick(_ s: inout StepRun, _ chaser: CoupleRole, _ v: PetController, _ h: PetController,
                           _ vs: PetController.CoupleSnapshot, _ hs: PetController.CoupleSnapshot, _ now: Double) {
        s.lastIssue = now
        let range = hs.range, pw = hs.panelWidth
        let runner = pet(chaser.other, v, h), chase = pet(chaser, v, h)
        let rx = runner.coupleCurrentX, cx = chase.coupleCurrentX
        if s.runDir > 0, rx >= range.upperBound - 6 { s.runDir = -1 }
        else if s.runDir < 0, rx <= range.lowerBound + 6 { s.runDir = 1 }
        runner.coupleFace(s.runDir)
        runner.coupleWalk(toX: s.runDir > 0 ? range.upperBound : range.lowerBound, speedFactor: 1.8, bounce: true)
        let gap = abs(rx - cx)
        let factor: CGFloat = gap > 0.6 * pw ? 2.4 : (gap < 0.35 * pw ? 1.5 : 2.0)
        let target = min(max(rx - s.runDir * 0.45 * pw, range.lowerBound), range.upperBound)
        chase.coupleFace(cx <= rx ? 1 : -1)
        chase.coupleWalk(toX: target, speedFactor: factor, bounce: true)
    }

    /// Follow: the leader strolls on, the follower trails about 1.2 panel widths behind.
    private func followTick(_ s: inout StepRun, _ leader: CoupleRole, _ v: PetController, _ h: PetController,
                            _ vs: PetController.CoupleSnapshot, _ hs: PetController.CoupleSnapshot, _ now: Double) {
        s.lastIssue = now
        let range = hs.range, pw = hs.panelWidth
        let lead = pet(leader, v, h), fol = pet(leader.other, v, h)
        let lx = lead.coupleCurrentX
        let edge = s.runDir > 0 ? range.upperBound - 20 : range.lowerBound + 20
        if abs(lx - edge) > 10 {
            lead.coupleFace(s.runDir)
            lead.coupleWalk(toX: edge, speedFactor: 0.9)
        } else {
            lead.coupleStop()
        }
        let target = min(max(lx - s.runDir * 1.2 * pw, range.lowerBound), range.upperBound)
        if abs(fol.coupleCurrentX - target) > 14 {
            fol.coupleFace(target >= fol.coupleCurrentX ? 1 : -1)
            fol.coupleWalk(toX: target, speedFactor: 1.15)
        } else {
            fol.coupleStop()
            fol.coupleFace(s.runDir)
        }
    }

    // MARK: Leaving

    private func leave(_ v: PetController, _ h: PetController) {
        v.coupleStop()
        h.coupleEnd()   // the host goes back to its day
        guard let vs = v.coupleSnapshot, let home = vs.home, let homeScr = PetController.screen(forDisplay: home),
              let hostScr = vs.display.flatMap({ PetController.screen(forDisplay: $0) }) else { completeVisit(); return }
        if home == vs.display {   // one screen: walk a little way off
            let away: CGFloat = vs.x >= h.coupleCurrentX ? 1 : -1
            let room = away > 0 ? vs.range.upperBound - vs.x : vs.x - vs.range.lowerBound
            let dir = room >= vs.panelWidth ? away : -away
            v.coupleFace(dir)
            v.coupleWalk(toX: min(max(vs.x + dir * vs.panelWidth * 2, vs.range.lowerBound), vs.range.upperBound))
            go(.parting)
            return
        }
        let dir: CGFloat = homeScr.frame.midX >= hostScr.frame.midX ? 1 : -1
        v.coupleFace(dir)
        v.coupleWalk(toX: dir > 0 ? vs.range.upperBound : vs.range.lowerBound)
        go(.backToEdge)
    }

    private func crossHome(_ v: PetController, _ vs: PetController.CoupleSnapshot) {
        guard let home = vs.home, let homeScr = PetController.screen(forDisplay: home),
              let hostScr = vs.display.flatMap({ PetController.screen(forDisplay: $0) }) else { startRecover(); return }
        let dir: CGFloat = homeScr.frame.midX >= hostScr.frame.midX ? 1 : -1
        let hr = PetLogic.walkRange(visibleFrame: homeScr.visibleFrame, panelWidth: vs.panelWidth)
        // Arrives at the near edge of home, then ends (the pet roams from there).
        v.coupleTravel(to: homeScr, x: dir > 0 ? hr.lowerBound : hr.upperBound)
        go(.crossingHome)
    }

    // MARK: Interruption and end

    private func startRecover() {
        // Interrupted before the push: still do what was asked.
        if let t = plan.turn { plan.turn = nil; screenTurnedAt = CACurrentMediaTime(); ScreenRotator.set(t.degrees, on: t.display) }
        mood.calmAfterAbort(); saveMood()
        queue = []; cur = nil; slots = []
        host?.coupleEnd()
        go(.recover)
    }

    private func recover(_ v: PetController, _ vs: PetController.CoupleSnapshot, _ h: PetController) {
        if vs.interrupted { return }   // still held / thrown / asleep: wait
        if vs.home == vs.display {
            finish()
            rescheduleNext()
        } else if !vs.traveling, let home = vs.home, let scr = PetController.screen(forDisplay: home) {
            v.coupleBegin()
            let r = PetLogic.walkRange(visibleFrame: scr.visibleFrame, panelWidth: vs.panelWidth)
            v.coupleTravel(to: scr, x: (r.lowerBound + r.upperBound) / 2)
            phaseStart = CACurrentMediaTime()
        }
        if CACurrentMediaTime() - phaseStart > 60 { v.coupleSnapHome(); finish(); rescheduleNext() }
    }

    private func completeVisit() {
        mood.add(.visit); saveMood()
        finish()
        rescheduleNext()
    }

    private func finish() {
        visitor?.coupleEnd()
        host?.coupleEnd()
        visitor = nil; host = nil
        launched = false
        queue = []; cur = nil; slots = []
        goodbyeQueued = false
        currentSceneID = nil
        phase = .idle
        saveMood()
    }
}
