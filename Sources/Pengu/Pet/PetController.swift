import AppKit
import Combine
import QuartzCore

// Portions adapted from Coucou (MIT, © Louis Raillé): roaming loop, drag monitors, fall,
// screen sleep / lock observers (DesktopMochi.swift).

/// Owns the pet window and moves it: roaming, hops, naps, drag, fall, multi-screen, persistence.
/// Pure decisions live in `PetLogic`; the penguin's look is the brain's job.
@MainActor
final class PetController {
    /// The main pet (owns the agent / chat / recap cards). With "a penguin on every screen" on, extra pets live in
    /// `companions`, one per other display, each pinned to its own screen.
    static let shared = PetController(isPrimary: true)
    private let isPrimary: Bool
    private init(isPrimary: Bool) { self.isPrimary = isPrimary }

    private var companions: [PetController] = []
    /// When set, this pet stays on that display (roams, is dragged and thrown only there).
    private var lockedDisplay: CGDirectDisplayID?
    /// Per-display persistence key suffix ("" for the primary pet).
    private var keySuffix = ""
    /// The size factor this pet's window currently uses (the settings value is shared, the window is not).
    private var appliedScale: CGFloat = 1
    private var observersInstalled = false
    /// The display this pet lives on (a visitor's `lockedDisplay` is temporarily the host's display).
    private var homeDisplay: CGDirectDisplayID?
    private var stack: PetStack?
    /// True while the CoupleDirector runs this pet (`pause` then returns `.directed`).
    private var coupleControlled = false
    private var faceDir: CGFloat = 1
    /// This pet's role while it is half of a couple (nil = single penguin).
    private(set) var coupleRole: CoupleRole?
    /// Couple chase: small running hops while walking.
    private var coupleBounce = false
    /// Last time the cursor was near / moving (user-return detection, primary only).
    private var lastCursorActive = CACurrentMediaTime()
    private var pokes = PokeTracker()
    private var lastRunToHer = 0.0
    private var syncSleeping = false

    // MARK: State

    private enum Mode {
        case standing(until: Double, looking: Bool)
        /// Resting awake: sits down for a while.
        case sitting(until: Double)
        case walking(target: CGFloat, speed: CGFloat)
        case hopping(start: Double)
        /// Jumping over the other penguin, then walking on to `target`.
        case leaping(start: Double, from: CGFloat, to: CGFloat, target: CGFloat, speed: CGFloat, directed: Bool)
        case traveling(start: Double, from: CGPoint, to: CGPoint, screen: NSScreen)
        case dragging
        case falling(v: CGFloat)
        /// Thrown: ballistic flight with bounces (PetFlight), ends in `.settled`.
        case flying(FlightState)
        case sleeping
        /// Couple mode: held in place by the CoupleDirector (no planning, no napping).
        case directed
        /// Couple mode: walking to `target` for the CoupleDirector (not cancelled by the cursor or a playing clip).
        case directedWalk(target: CGFloat, speed: CGFloat)
        /// Couple mode: held in place, sitting (cosy scenes, naps).
        case directedSit
    }

    private let defaults = UserDefaults.standard
    private var panel: NSPanel?
    private var view: PetView?
    private var brain: PenguinBrain?
    private var timer: Timer?
    private var mode: Mode = .standing(until: 0, looking: false)
    private var motion = PetMotion()

    private var x: CGFloat = 0
    private var y: CGFloat = 0
    private var screen: NSScreen?
    private var lastTick = CACurrentMediaTime()
    private var lastInteraction = CACurrentMediaTime()
    private var sleepDelay: Double = 240
    private var lastMouse = CGPoint.zero

    private var pressing = false
    private var pressPoint = CGPoint.zero
    private var grab = CGVector(dx: 0, dy: 0)
    /// Recent pointer positions while dragging (for the release velocity).
    private var dragSamples: [PetLogic.PointerSample] = []

    private var screenOff = false
    private var locked = false
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var agentCancellables = Set<AnyCancellable>()
    private var steadyMood: AgentMood = .quiet
    private var lastOneShot = Date.distantPast
    private var monitors: [Any] = []

    private(set) var isVisible: Bool = true
    /// True while asleep (on its own or via `sleepNow()`).
    var isSleeping: Bool { if case .sleeping = mode { return true } else { return false } }

    var roamingEnabled: Bool {
        get { defaults.object(forKey: "pengu.roaming") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pengu.roaming") }
    }

    private var suspended: Bool { screenOff || locked }
    private var feet: CGPoint { PetGeometry.windowFeet }
    private var panelSize: CGSize { PetGeometry.windowSize }
    /// Pet size factor (1 = 100 %): the real window is this much bigger than the design 200x240 pt.
    private var sc: CGFloat { PetGeometry.scale }
    private var prefs: PetPrefs { PetPrefs.current }

    // MARK: Public API

    /// A penguin on every screen (when more than one display is connected). Default on.
    var perScreenEnabled: Bool {
        get { defaults.object(forKey: "pengu.perScreen") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pengu.perScreen"); reconcileScreens() }
    }

    func start() { start(on: nil) }

    private func start(on display: NSScreen?) {
        guard panel == nil, let v = PetView.make() else { return }
        if isPrimary { PetPrefs.current = PetPrefs.load(from: defaults) }
        PetGeometry.scale = PetPrefs.current.scale
        appliedScale = PetGeometry.scale
        if let display { lockedDisplay = Self.displayID(display); homeDisplay = lockedDisplay }
        let b = PenguinBrain(renderer: v.renderer)
        v.brain = b
        v.usesFurSetting = true
        let stack = PetStack(petView: v)
        self.stack = stack
        b.effects = stack.host
        brain = b
        view = v
        let p = NSPanel(contentRect: NSRect(origin: .zero, size: panelSize),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = false
        applyWindowPrefs(p)
        p.ignoresMouseEvents = true
        p.isReleasedWhenClosed = false
        p.contentView = stack
        panel = p
        if isPrimary {
            AgentCardController.shared.attach(to: p)
            ChatCardController.shared.attach(to: p)
            RecapCardController.shared.attach(to: p)   // Recap card
            FileDropController.shared.attach(to: p)
        }
        observeAgents()

        isVisible = defaults.object(forKey: "pengu.visible") as? Bool ?? true
        placeInitially()
        sleepDelay = PetLogic.sleepDelay(minutes: PenguSettings.currentSleepMinutes(), roll: Double.random(in: 0..<1), level: prefs.activity)
        installMonitors()
        installObservers()
        applyRunState()
        reconcileScreens()
    }

    // MARK: One penguin per screen

    private static func displayID(_ s: NSScreen) -> CGDirectDisplayID? {
        (s.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }

    private func lockedScreen() -> NSScreen? {
        guard let id = lockedDisplay else { return nil }
        return NSScreen.screens.first { Self.displayID($0) == id }
    }

    /// Primary only: makes sure there is exactly one pet per connected display (or just the primary one when the
    /// setting is off or there is a single screen).
    private func reconcileScreens() {
        guard isPrimary, panel != nil else { return }
        if !CoupleDirector.shared.isTurningScreen { CoupleDirector.shared.abortVisit() }
        let screens = NSScreen.screens
        if coupleOnOneScreen, screens.count == 1, let only = screens.first, let id = Self.displayID(only) {
            pairOnOneScreen(only, id: id)
            return
        }
        guard perScreenEnabled, screens.count > 1 else {
            companions.forEach { $0.shutdown() }
            companions = []
            lockedDisplay = nil
            homeDisplay = nil
            applyCoupleSettings()
            return
        }
        if lockedScreen() == nil {
            lockedDisplay = nil
            let cur = screen ?? nearestScreen(CGPoint(x: x, y: y))
            lockedDisplay = cur.flatMap(Self.displayID)
            homeDisplay = lockedDisplay
            if let l = lockedScreen() { screen = l }
        }
        let ids = Set(screens.compactMap(Self.displayID))
        companions.removeAll { c in
            if let id = c.homeDisplay, ids.contains(id), id != homeDisplay { return false }
            c.shutdown()
            return true
        }
        let taken = Set(companions.compactMap { $0.homeDisplay } + [homeDisplay].compactMap { $0 })
        for s in screens {
            guard let id = Self.displayID(s), !taken.contains(id) else { continue }
            let c = PetController(isPrimary: false)
            c.keySuffix = ".\(id)"
            c.start(on: s)
            companions.append(c)
        }
        applyCoupleSettings()
    }

    /// One screen with "both penguins on one screen" on: exactly one companion, on the same display as the primary.
    private func pairOnOneScreen(_ s: NSScreen, id: CGDirectDisplayID) {
        lockedDisplay = id
        homeDisplay = id
        screen = s
        if companions.count != 1 || companions.first?.homeDisplay != id {
            companions.forEach { $0.shutdown() }
            let c = PetController(isPrimary: false)
            c.keySuffix = ".\(id)"
            c.start(on: s)
            companions = [c]
            c.standApart(from: x)
        }
        applyCoupleSettings()
    }

    /// Moves aside when it would start on top of the other penguin.
    private func standApart(from other: CGFloat) {
        guard let s = screen, abs(x - other) < panelSize.width else { return }
        let r = range(s)
        let right = other + panelSize.width * 1.5
        x = right <= r.upperBound ? right : PetLogic.clamp(other - panelSize.width * 1.5, to: r)
        panel?.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func shutdown() {
        timer?.invalidate()
        timer = nil
        for m in monitors { NSEvent.removeMonitor(m) }
        monitors = []
        for (c, o) in observers { c.removeObserver(o) }
        observers = []
        observersInstalled = false
        agentCancellables.removeAll()
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        view = nil
        brain = nil
    }

    func setVisible(_ visible: Bool) {
        companions.forEach { $0.setVisible(visible) }
        isVisible = visible
        defaults.set(visible, forKey: "pengu.visible")
        guard panel != nil else { return }
        if visible { lastInteraction = CACurrentMediaTime() }
        applyRunState()
    }

    /// Plays a reaction clip (Brain/Reactions) now: wakes the pet if needed. Used by the menu bar preview.
    func playReaction(named name: String) {
        guard panel != nil else { return }
        companions.forEach { $0.playReaction(named: name) }
        if isSleeping { wake() } else { touch() }
        brain?.handle(.react(name))
    }

    func sleepNow() {
        companions.forEach { $0.sleepNow() }
        guard panel != nil else { return }
        switch mode {
        case .sleeping, .dragging, .falling, .flying: return
        default: break
        }
        if let s = screen { y = floorY(s) }
        fallAsleep()
    }

    func wakeUp() {
        companions.forEach { $0.wakeUp() }
        guard isSleeping else { return }
        wake()
    }

    // MARK: Couple mode

    var coupleEnabled: Bool {
        get { defaults.object(forKey: "pengu.couple") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pengu.couple"); reconcileScreens() }
    }
    /// Opt-in: both penguins even with a single screen (default off).
    var coupleSingleScreen: Bool {
        get { defaults.bool(forKey: "pengu.couple.singleScreen") }
        set { defaults.set(newValue, forKey: "pengu.couple.singleScreen"); reconcileScreens() }
    }
    private var coupleOnOneScreen: Bool { coupleEnabled && coupleSingleScreen }
    var coupleFrequency: CoupleFrequency {
        get { (defaults.string(forKey: "pengu.couple.freq")).flatMap(CoupleFrequency.init(rawValue:)) ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: "pengu.couple.freq"); CoupleDirector.shared.rescheduleNext() }
    }
    var coupleScenes: CoupleSceneFrequency {
        get { defaults.string(forKey: "pengu.couple.scenes").flatMap(CoupleSceneFrequency.init(rawValue:)) ?? .sometimes }
        set { defaults.set(newValue.rawValue, forKey: "pengu.couple.scenes") }
    }
    var coupleVisitLength: CoupleVisitLength {
        get { defaults.string(forKey: "pengu.couple.length").flatMap(CoupleVisitLength.init(rawValue:)) ?? .normal }
        set { defaults.set(newValue.rawValue, forKey: "pengu.couple.length") }
    }
    /// "Hammer scenes": slapstick scenes with the giant hammer (default on).
    var coupleHammer: Bool {
        get { defaults.object(forKey: "pengu.couple.hammer") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pengu.couple.hammer") }
    }
    /// True while the agent / chat card is open (hammer and chase scenes never start then).
    var coupleCardOpen: Bool { isPrimary && (AgentCardController.shared.isShown || ChatCardController.shared.isShown) }
    /// False (default): the pet on the first screen is "him"; true: it is "her".
    var coupleSwapped: Bool {
        get { defaults.bool(forKey: "pengu.couple.swap") }
        set { defaults.set(newValue, forKey: "pengu.couple.swap"); applyCoupleSettings() }
    }
    /// Panel read-out: every pet (the primary first, then one per extra screen). Only the primary has companions.
    /// This pet's window (the card follows it when the event is on this pet's screen).
    var cardPanel: NSPanel? { panel }
    var panelPets: [PetController] { isPrimary ? [self] + companions : [self] }
    /// Name of the display this pet lives on (panel read-out).
    var panelScreenName: String {
        homeDisplay.flatMap { Self.screen(forDisplay: $0) }?.localizedName ?? NSScreen.main?.localizedName ?? "Screen"
    }
    /// True when a couple (two pets, couple mode on) is on screen.
    var isCoupled: Bool { isPrimary && coupleEnabled && !companions.isEmpty }
    /// Forces a visit now (panel button); false when it cannot start right now.
    @discardableResult
    func callPartner() -> Bool { CoupleDirector.shared.startVisitNow() }
    /// Plays one catalogue scene now (panel "Play scene").
    @discardableResult
    func playScene(_ id: String) -> Bool { CoupleDirector.shared.playNow(id) }

    private var partnerPet: PetController? {
        guard coupleEnabled else { return nil }
        if isPrimary { return companions.first }
        let p = PetController.shared
        return p.companions.isEmpty ? nil : p
    }

    /// Primary: gives each pet its role (outfit) and (re)attaches the director to the pair.
    private func applyCoupleSettings() {
        guard isPrimary else { return }
        let pair = coupleEnabled ? companions.first : nil
        let mine: CoupleRole = coupleSwapped ? .her : .him
        stack?.setRole(pair == nil ? nil : mine)
        pair?.stack?.setRole(mine.other)
        companions.dropFirst().forEach { $0.stack?.setRole(nil) }
        coupleRole = pair == nil ? nil : mine
        pair?.coupleRole = mine.other
        companions.dropFirst().forEach { $0.coupleRole = nil }
        brain?.personality = pair == nil ? .neutral : (mine == .him ? .him : .her)
        pair?.brain?.personality = mine.other == .him ? .him : .her
        companions.dropFirst().forEach { $0.brain?.personality = .neutral }
        CoupleDirector.shared.attach(primary: pair == nil ? nil : self, partner: pair)
    }

    /// The partner was poked: sometimes glances over with a wink.
    private func partnerPoked() {
        guard panel != nil, !coupleControlled, Double.random(in: 0..<1) < 0.4 else { return }
        switch mode {
        case .standing, .sitting, .walking:
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                MainActor.assumeIsolated { self?.brain?.handle(.react("wink")) }
            }
        default: break
        }
    }

    struct CoupleSnapshot {
        var x: CGFloat
        var display: CGDirectDisplayID?
        var home: CGDirectDisplayID?
        var range: ClosedRange<CGFloat>
        var panelWidth: CGFloat
        /// Awake, on the floor doing its own thing (or already directed), nothing in the way: a visit may start.
        var ready: Bool
        /// Dragged / thrown / asleep / hidden / card open: a running visit must stop.
        var interrupted: Bool
        var walking: Bool
        var traveling: Bool
        var flying = false
    }

    private var isFlying: Bool { if case .flying = mode { return true } else { return false } }

    /// She threw this one: a real throw (bounces, wall splat), velocity in design points per second.
    func coupleLaunch(vx: CGFloat, vy: CGFloat) {
        guard let s = screen else { return }
        mode = .flying(FlightState(x: x, y: y, velocity: CGVector(dx: vx * sc, dy: vy * sc), bounds: flightBounds(s), scale: sc))
    }

    var coupleThrows: Bool {
        get { defaults.object(forKey: "pengu.couple.throws") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "pengu.couple.throws") }
    }

    var coupleSnapshot: CoupleSnapshot? {
        guard panel != nil, let s = screen else { return nil }
        var ready = false, interrupted = false, walking = false, traveling = false
        let cardOpen = isPrimary && (AgentCardController.shared.isShown || ChatCardController.shared.isShown)
        switch mode {
        case .standing, .sitting, .hopping: ready = true
        case .walking: ready = true; walking = true
        case .leaping: ready = true; walking = true
        case .directed: ready = true
        case .directedWalk: ready = true; walking = true
        case .directedSit: ready = true
        case .traveling: traveling = true
        case .dragging, .falling, .flying, .sleeping: interrupted = true
        }
        if cardOpen || !isVisible || suspended { interrupted = true; ready = false }
        if brain?.wantsToStayStill == true && !coupleControlled { ready = false }
        return CoupleSnapshot(x: x, display: Self.displayID(s), home: homeDisplay, range: range(s), panelWidth: panelSize.width,
                              ready: ready, interrupted: interrupted, walking: walking, traveling: traveling, flying: isFlying)
    }

    var coupleWalkSpeed: CGFloat { 48 * sc }
    var coupleCurrentX: CGFloat { x }

    static func screen(forDisplay id: CGDirectDisplayID) -> NSScreen? { NSScreen.screens.first { displayID($0) == id } }

    /// The director takes over this pet (it stops where it stands).
    func coupleBegin() {
        coupleControlled = true
        switch mode {
        case .dragging, .falling, .flying, .sleeping, .traveling, .leaping: break
        default: mode = .directed
        }
    }

    /// The director lets go: normal behaviour again (the pet stays where it is).
    func coupleEnd() {
        coupleControlled = false
        coupleBounce = false
        if case .directed = mode { mode = pause(CACurrentMediaTime()) }
        if case .directedWalk = mode { mode = pause(CACurrentMediaTime()) }
        if case .directedSit = mode { mode = pause(CACurrentMediaTime()) }
        lastInteraction = CACurrentMediaTime()
        save()
    }

    /// Walks to `tx`. `speedFactor` 1 = the normal couple stroll (48 pt/s design), ~2 = running; `bounce` adds small hops.
    func coupleWalk(toX tx: CGFloat, speedFactor: CGFloat = 1, bounce: Bool = false) {
        guard let s = screen else { return }
        switch mode {
        case .dragging, .falling, .flying, .sleeping, .traveling, .leaping: return
        default: break
        }
        let target = PetLogic.clamp(tx, to: range(s))
        coupleBounce = bounce
        mode = .directedWalk(target: target, speed: coupleWalkSpeed * max(0.2, min(8, speedFactor)))
    }

    /// Sits down in place (the director keeps it there until the next walk or the end of the visit).
    func coupleSit() {
        switch mode {
        case .dragging, .falling, .flying, .sleeping, .traveling, .leaping: return
        default: mode = .directedSit
        }
        coupleBounce = false
    }

    /// Stops where it stands.
    func coupleStop() {
        switch mode {
        case .directedWalk, .directedSit: mode = .directed
        default: break
        }
        coupleBounce = false
    }

    /// Plays the first of `names` that is a known clip (a quiet solo reaction; skipped while busy, asleep or directed).
    func coupleReact(_ names: [String]) {
        guard panel != nil, !coupleControlled, let n = names.first(where: { ReactionCatalog.named($0) != nil }) else { return }
        switch mode {
        case .standing, .sitting, .walking: touch(); brain?.handle(.react(n))
        default: break
        }
    }

    /// Walks off this screen onto `dest` (the pet is locked to `dest` from now on), landing at x.
    func coupleTravel(to dest: NSScreen, x tx: CGFloat) {
        guard let id = Self.displayID(dest) else { return }
        lockedDisplay = id
        let r = range(dest)
        mode = .traveling(start: CACurrentMediaTime(), from: CGPoint(x: x, y: y),
                          to: CGPoint(x: PetLogic.clamp(tx, to: r), y: floorY(dest)), screen: dest)
    }

    /// The playing clip's window-order request (nil = no preference).
    var coupleFrontRequest: Bool? { coupleControlled ? brain?.frontRequest : nil }

    /// Puts this pet's window directly above `other`'s (cheap when already there).
    func coupleOrder(above other: PetController) {
        guard let a = panel, let b = other.panel, a.isVisible, b.isVisible, coupleTopWindow != a.windowNumber else { return }
        a.order(.above, relativeTo: b.windowNumber)
        coupleTopWindow = a.windowNumber; other.coupleTopWindow = a.windowNumber
    }
    var coupleTopWindow = 0

    func coupleFace(_ dir: CGFloat) { faceDir = dir >= 0 ? 1 : -1; touch() }

    func couplePlay(_ clip: String) {
        touch()
        brain?.handle(.react(clip))
    }

    /// Back on its home screen right now (an interrupted visit, a display change).
    func coupleSnapHome() {
        guard let id = homeDisplay, let s = Self.screen(forDisplay: id) else { return }
        lockedDisplay = id
        screen = s
        x = PetLogic.clamp(x, to: range(s))
        y = floorY(s)
        panel?.setFrameOrigin(NSPoint(x: x, y: y))
        if case .traveling = mode { mode = .directed }
    }

    // MARK: Live settings

    /// Window level and Spaces behaviour from the settings.
    private func applyWindowPrefs(_ p: NSPanel) {
        p.level = prefs.alwaysOnTop ? .floating : .normal
        var b: NSWindow.CollectionBehavior = [.stationary, .ignoresCycle, .fullScreenAuxiliary]
        b.insert(prefs.allSpaces ? .canJoinAllSpaces : .moveToActiveSpace)
        p.collectionBehavior = b
    }

    /// Called by `PenguSettings` after any setting changed: applies size, window level / Spaces and fur quality live.
    func prefsChanged() {
        companions.forEach { $0.prefsChanged() }
        guard let panel else { return }
        applyWindowPrefs(panel)
        brain?.idleReactions.setFrequency(prefs.idleReactions)
        view?.refreshFurQuality()
        let newScale = prefs.scale
        if abs(newScale - appliedScale) > 0.0005 { resize(to: newScale) }
        // Re-roll the sleep delay for the new activity level.
        sleepDelay = PetLogic.sleepDelay(minutes: PenguSettings.currentSleepMinutes(), roll: Double.random(in: 0..<1), level: prefs.activity)
    }

    /// Changes the pet size around the bottom centre (the feet stay where they are), inside the visible frame.
    private func resize(to newScale: CGFloat) {
        guard let panel else { return }
        let oldScale = appliedScale
        PetGeometry.scale = oldScale      // (the setting is shared; read this window's old feet at its own old size)
        let oldFeet = feet
        PetGeometry.scale = newScale
        appliedScale = newScale
        let size = panelSize
        let s = screen ?? nearestScreen(CGPoint(x: x, y: y))
        var grounded = true
        switch mode {
        case .falling, .flying, .dragging, .hopping, .leaping, .traveling: grounded = false
        default: break
        }
        if let s {
            screen = s
            let o = PetLogic.resizedOrigin(origin: CGPoint(x: x, y: y), oldFeet: oldFeet, newFeet: feet, newSize: size,
                                           visibleFrame: s.visibleFrame, floorY: floorY(s), grounded: grounded)
            x = o.x
            y = o.y
        }
        // Keep the running mode consistent with the new size.
        let now = CACurrentMediaTime()
        switch mode {
        case .walking, .traveling, .hopping, .leaping:
            if let s { y = floorY(s) }
            mode = .standing(until: now + 0.4, looking: false)
        case .dragging:
            grab = CGVector(dx: grab.dx * newScale / oldScale, dy: grab.dy * newScale / oldScale)
        case .flying(var fs):
            fs.x = x; fs.y = y
            fs.vx *= newScale / oldScale; fs.vy *= newScale / oldScale
            fs.scale = newScale
            mode = .flying(fs)
        case .falling(let v):
            mode = .falling(v: v * newScale / oldScale)
        default: break
        }
        panel.setFrame(NSRect(origin: NSPoint(x: x, y: y), size: size), display: true)
        if AgentCardController.shared.follows(panel) { AgentCardController.shared.update(petFrame: panel.frame) }
        save()
    }

    // MARK: Run state

    private func applyRunState() {
        guard let panel, let view else { return }
        let run = isVisible && !suspended
        view.suspended = !run
        if isVisible {
            panel.setFrameOrigin(NSPoint(x: x, y: y))
            panel.orderFrontRegardless()
        } else {
            panel.orderOut(nil)
        }
        if run {
            guard timer == nil else { return }
            lastTick = CACurrentMediaTime()
            startTimer()
        } else {
            timer?.invalidate()
            timer = nil
            pressing = false
            if case .dragging = mode { endDrag() }
        }
    }

    // MARK: Agents -> pet mood

    /// Sends what the AI agents are doing to the brain: one-shot reactions (needs you / finished / error) from the
    /// store's attention notification, and the steady mood (needs you / working / quiet) from the session store.
    private func observeAgents() {
        guard agentCancellables.isEmpty else { return }
        let n = NotificationCenter.default.addObserver(forName: .penguAgentAttention, object: nil, queue: .main) { [weak self] note in
            let phase = (note.userInfo?["phase"] as? String).flatMap(SessionPhase.init(rawValue:))
            let screen = (note.userInfo?["screen"] as? UInt32).map { CGDirectDisplayID($0) }
            MainActor.assumeIsolated { self?.attention(phase, screen: screen) }
        }
        observers.append((NotificationCenter.default, n))
        let store = SessionStore.shared
        store.objectWillChange
            .debounce(for: .milliseconds(80), scheduler: RunLoop.main)
            .sink { [weak self] _ in MainActor.assumeIsolated { self?.refreshSteadyMood() } }
            .store(in: &agentCancellables)
    }

    /// The display this pet lives on, when there is a pet per screen (nil with a single pet: it reacts to everything).
    var ownDisplay: CGDirectDisplayID? { isPrimary ? (companions.isEmpty ? nil : homeDisplay) : homeDisplay }

    /// The pet (primary or companion) living on display `id`.
    func pet(onDisplay id: CGDirectDisplayID) -> PetController? {
        ([self] + companions).first { $0.ownDisplay == id }
    }

    private func attention(_ phase: SessionPhase?, screen: CGDirectDisplayID? = nil) {
        // A finished / needs-you event from a session on another screen belongs to that screen's pet.
        if let screen, let mine = ownDisplay, mine != screen { return }
        // The second pet of a couple reacts a beat later, so the two don't move in lockstep.
        guard isPrimary else {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 0.35...0.8)) { [weak self] in
                MainActor.assumeIsolated { self?.attentionNow(phase) }
            }
            return
        }
        attentionNow(phase)
    }

    private func attentionNow(_ phase: SessionPhase?) {
        guard panel != nil, let phase else { return }
        switch phase {
        case .waitingPermission, .waitingAnswer:
            wakeForAgents()
            steadyMood = .needsYou
            brain?.handle(.agent(.needsYou))
        case .finished:
            wakeForAgents()
            lastOneShot = Date()
            brain?.handle(.agent(.finished))
            if isPrimary { CoupleDirector.shared.trigger(.taskFinished) }
        case .error:
            wakeForAgents()
            lastOneShot = Date()
            brain?.handle(.agent(.error))
            if isPrimary { CoupleDirector.shared.trigger(.error) }
        default:
            break
        }
    }

    private func wakeForAgents() {
        if isSleeping { wake() } else { touch() }
    }

    private func refreshSteadyMood() {
        let store = SessionStore.shared
        let mood: AgentMood
        if !store.pendingPermissions.isEmpty || !store.pendingQuestions.isEmpty {
            mood = .needsYou
        } else {
            switch store.overallPhase {
            case .working, .thinking: mood = .working
            default: mood = .quiet
            }
        }
        guard mood != steadyMood else { return }
        let previous = steadyMood
        steadyMood = mood
        // Leaving "needs you" or "working" for quiet right after a celebration / error must not cut it short.
        if mood == .quiet, Date().timeIntervalSince(lastOneShot) < 3 { return }
        if mood == .needsYou, previous != .needsYou { return }   // the attention notification already reacted
        brain?.handle(.agent(mood))
    }

    // MARK: Passing each other

    private static let leapDuration = 0.65

    /// Both on one screen: a walker whose path leads past the other penguin jumps over it instead of walking through.
    /// A free stroll that would end on top of the other one stops short of it.
    private func passPartner(_ now: Double) {
        let target: CGFloat, speed: CGFloat, directed: Bool
        switch mode {
        case .walking(let t, let s): target = t; speed = s; directed = false
        case .directedWalk(let t, let s): target = t; speed = s; directed = true
        default: return
        }
        guard let other = partnerPet, let scr = screen, let theirs = other.screen,
              Self.displayID(scr) == Self.displayID(theirs), other.panel?.isVisible == true,
              abs(other.y - y) < panelSize.height * 0.25 else { return }
        if case .leaping = other.mode { return }
        let dir: CGFloat = target >= x ? 1 : -1
        let ahead = (other.x - x) * dir
        let near = panelSize.width * 0.6, clear = panelSize.width * 0.75
        guard ahead > 0, ahead < near else { return }
        let beyond = (target - other.x) * dir
        let landing = other.x + dir * clear
        if beyond > panelSize.width * 0.5, range(scr).contains(landing) {
            mode = .leaping(start: now, from: x, to: landing, target: target, speed: speed, directed: directed)
            if let a = panel, let b = other.panel { a.order(.above, relativeTo: b.windowNumber) }
            brain?.handle(.react("leap-\(Int.random(in: 0..<4))"))
        } else if !directed, beyond > -near {
            mode = pause(now)
        }
    }

    // MARK: Placement and screens

    private func floorY(_ s: NSScreen) -> CGFloat {
        PetLogic.floorY(visibleMinY: s.visibleFrame.minY, feetY: feet.y)
    }

    private func flightBounds(_ s: NSScreen) -> FlightBounds {
        FlightBounds.make(visibleFrame: s.visibleFrame, body: PetGeometry.windowBodyRect, floorY: floorY(s))
    }

    private func recordSample(_ m: CGPoint) {
        let now = CACurrentMediaTime()
        dragSamples.append(PetLogic.PointerSample(t: now, p: m))
        dragSamples.removeAll { now - $0.t > 0.35 }
    }

    private func range(_ s: NSScreen) -> ClosedRange<CGFloat> {
        PetLogic.walkRange(visibleFrame: s.visibleFrame, panelWidth: panelSize.width)
    }

    private func screenContaining(_ p: CGPoint) -> NSScreen? {
        NSScreen.screens.first { $0.frame.contains(p) }
    }

    /// Screen under a point, or the nearest one.
    private func nearestScreen(_ p: CGPoint) -> NSScreen? {
        if let l = lockedScreen() { return l }
        if let s = screenContaining(p) { return s }
        return NSScreen.screens.min {
            hypot($0.frame.midX - p.x, $0.frame.midY - p.y) < hypot($1.frame.midX - p.x, $1.frame.midY - p.y)
        }
    }

    private func placeInitially() {
        var target: NSScreen? = lockedScreen() ?? NSScreen.main ?? NSScreen.screens.first
        var px = (target?.visibleFrame.midX ?? 400) - panelSize.width / 2
        if defaults.object(forKey: "pengu.posX" + keySuffix) != nil, defaults.object(forKey: "pengu.posY" + keySuffix) != nil {
            let sx = defaults.double(forKey: "pengu.posX" + keySuffix)
            let sy = defaults.double(forKey: "pengu.posY" + keySuffix)
            if let s = screenContaining(CGPoint(x: sx + panelSize.width / 2, y: sy + feet.y)),
               lockedDisplay == nil || Self.displayID(s) == lockedDisplay {
                target = s
                px = sx
            }
        }
        screen = target
        guard let s = target else { return }
        x = PetLogic.clamp(px, to: range(s))
        y = floorY(s)
        mode = .standing(until: CACurrentMediaTime() + 1, looking: false)
    }

    private func save() {
        guard !coupleControlled, lockedDisplay == homeDisplay, let s = screen else { return }
        defaults.set(Double(x), forKey: "pengu.posX" + keySuffix)
        defaults.set(Double(floorY(s)), forKey: "pengu.posY" + keySuffix)
    }

    private func screensChanged() {
        guard panel != nil else { return }
        reconcileScreens()
        switch mode {
        case .dragging, .traveling: return
        default: break
        }
        let mid = CGPoint(x: x + panelSize.width / 2, y: y + feet.y)
        guard let s = nearestScreen(mid) else { return }
        screen = s
        x = PetLogic.clamp(x, to: range(s))
        switch mode {
        case .falling, .flying: break
        default: y = floorY(s)
        }
        if case .walking = mode { mode = .standing(until: CACurrentMediaTime() + 0.5, looking: false) }
        panel?.setFrameOrigin(NSPoint(x: x, y: y))
    }

    // MARK: Sleep / wake

    private func fallAsleep() {
        mode = .sleeping
        brain?.handle(.fellAsleep)
        save()
        if !syncSleeping { partnerPet?.partnerFellAsleep() }
    }

    /// The partner went to sleep: yawn, and nod off a few seconds later if nothing is going on (both sleep together).
    private func partnerFellAsleep() {
        guard panel != nil, !coupleControlled, !isSleeping else { return }
        let plan = CoupleReactionLogic.plan(.partnerFellAsleep, together: false, roll: Double.random(in: 0..<1))
        coupleReact(plan.himClips)
        let delay = plan.sleepFollowDelay ?? 6
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.panel != nil, !self.coupleControlled else { return }
                let idle = CACurrentMediaTime() - self.lastInteraction > 20
                switch self.mode {
                case .standing, .sitting:
                    guard idle else { return }
                    self.syncSleeping = true
                    if let s = self.screen { self.y = self.floorY(s) }
                    self.fallAsleep()
                    self.syncSleeping = false
                default: break
                }
            }
        }
    }

    private func wake() {
        lastInteraction = CACurrentMediaTime()
        sleepDelay = PetLogic.sleepDelay(minutes: PenguSettings.currentSleepMinutes(), roll: Double.random(in: 0..<1), level: prefs.activity)
        mode = .standing(until: lastInteraction + 0.8, looking: false)
        brain?.handle(.wokeUp)
    }

    private func touch() {
        lastInteraction = CACurrentMediaTime()
    }

    // MARK: Loop

    private func pause(_ now: Double) -> Mode {
        if coupleControlled { return .directed }
        // GROOVE: a little more eager to move on while music plays (pauses 20 % shorter; Calm / Normal / Lively and the roam
        // bounds are unchanged, off with the groove pref or Reduce motion).
        let eager = GrooveRoam.pauseFactor(grooving: MusicSignal.shared.isPlaying && MusicPrefs.grooveEnabled(), reduceMotion: prefs.reduceMotion)
        return .standing(until: now + PetLogic.pauseDuration(roll: Double.random(in: 0..<1), level: prefs.activity) * eager, looking: false)
    }

    /// Loop rate: 30 Hz awake (matches the 30 fps render), 10 Hz asleep (CPU).
    private var timerInterval: Double = 0
    /// 60 Hz while dragged or falling (follows the hand smoothly), 30 Hz otherwise, 10 Hz asleep.
    private var wantedInterval: Double {
        switch mode {
        case .dragging, .falling, .flying: return 1.0 / 60.0
        case .sleeping: return 1.0 / 10.0
        default: return 1.0 / 30.0
        }
    }
    private func startTimer() {
        timer?.invalidate()
        timerInterval = wantedInterval
        let t = Timer(timeInterval: timerInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = timerInterval * 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func retimeIfNeeded() {
        guard timer != nil else { return }
        if wantedInterval != timerInterval { startTimer() }
    }

    private func tick() {
        guard let panel, let view, let brain else { return }
        let now = CACurrentMediaTime()
        let dt = min(0.05, now - lastTick)
        lastTick = now
        let mouse = NSEvent.mouseLocation
        if screen == nil { screen = nearestScreen(CGPoint(x: x, y: y)) }
        guard let scr = screen else { return }

        // Click-through except over the body.
        let local = CGPoint(x: mouse.x - x, y: mouse.y - y)
        var dragging = false
        if case .dragging = mode { dragging = true }
        let over = PetGeometry.isOverWindowBody(local)
        let wantIgnore = !(over || dragging)
        if panel.ignoresMouseEvents != wantIgnore { panel.ignoresMouseEvents = wantIgnore }

        // Cursor: distance to the body, offset from the head, activity near the pet.
        let bodyCentre = CGPoint(x: x + PetGeometry.windowBodyRect.midX, y: y + PetGeometry.windowBodyRect.midY)
        let dist = hypot(mouse.x - bodyCentre.x, mouse.y - bodyCentre.y)
        let moved = hypot(mouse.x - lastMouse.x, mouse.y - lastMouse.y)
        lastMouse = mouse
        if PetLogic.isCursorActive(distance: dist, moved: moved, scale: sc) {
            lastInteraction = now
            if isPrimary {
                let away = now - lastCursorActive
                if away > 900, !coupleControlled { CoupleDirector.shared.trigger(.userReturned) }
                lastCursorActive = now
            }
        }
        let near = PetLogic.noticesCursor(distance: dist, scale: sc)
        let head = PetGeometry.windowHead

        var m = motion
        m.walking = false
        m.speed = 0
        m.airborne = false
        m.dragging = false
        m.hop = nil
        m.lookingAround = false
        m.sleeping = false
        m.sitting = false
        m.flightVelocity = .zero
        m.spin = 0
        m.stuck = false
        m.dragVelocity = .zero
        m.heightAboveFloor = 0
        // The brain and the effects work in design points: offsets, speeds and heights are divided by the pet scale.
        m.cursorOffset = CGVector(dx: (mouse.x - (x + head.x)) / sc, dy: (mouse.y - (y + head.y)) / sc)
        // Stand still while the agent card is open (a card that walks away can't be clicked).
        let cardOpen = isPrimary && (AgentCardController.shared.isShown || ChatCardController.shared.isShown)
        let still = brain.wantsToStayStill || cardOpen
        brain.idleReactionsBlocked = cardOpen
        let floor = floorY(scr)

        switch mode {
        case .sleeping:
            m.sleeping = true

        case .directed:
            y = floor
            m.direction = faceDir

        case .directedSit:
            y = floor
            m.sitting = true
            m.direction = faceDir

        case .directedWalk(let target, let speed):
            y = floor + (coupleBounce ? abs(sin(now * 9)) * 7 * sc : 0)
            let dir = PetLogic.direction(from: x, to: target, keeping: m.direction)
            let r = PetLogic.stepToward(x, target: target, speed: speed, dt: dt)
            x = r.x
            m.walking = true
            m.direction = dir
            m.speed = speed / sc
            faceDir = dir
            if r.arrived {
                m.walking = false
                m.speed = 0
                y = floor
                coupleBounce = false
                mode = .directed
            }

        case .dragging:
            m.dragging = true
            recordSample(mouse)
            moveDragged(to: mouse)
            let dv = PetLogic.releaseVelocity(samples: dragSamples, now: now)
            m.dragVelocity = CGVector(dx: dv.dx / sc, dy: dv.dy / sc)
            m.heightAboveFloor = max(0, y - floor) / sc

        case .falling(let v):
            let r = PetLogic.fallStep(y: y, v: v, floorY: floor, dt: dt, speedLimit: brain.fallSpeedLimit.map { $0 * sc }, scale: sc)
            y = r.y
            m.airborne = true
            if let speed = r.landedSpeed {
                m.airborne = false
                mode = pause(now)
                brain.handle(.landed(speed: speed / sc))
                save()
            } else {
                mode = .falling(v: r.v)
            }

        case .flying(var fs):
            let b = flightBounds(scr)
            let events = PetFlight.step(&fs, bounds: b, dt: dt)
            x = fs.x
            y = fs.y
            m.airborne = fs.phase != .settled
            m.flightVelocity = CGVector(dx: fs.vx / sc, dy: fs.vy / sc)
            m.spin = fs.spin
            m.heightAboveFloor = max(0, y - floor) / sc
            switch fs.phase {
            case .stuckWall, .stuckCeiling: m.stuck = true
            default: break
            }
            for e in events {
                switch e {
                case .bounce(let sp, let n): brain.handle(.bounced(speed: sp, normal: n))
                case .wallSplat(let side): brain.handle(.wallSplat(side: side))
                case .ceilingBonk: brain.handle(.ceilingBonk)
                case .settled:
                    m.airborne = false
                    m.flightVelocity = .zero
                    m.spin = 0
                    brain.handle(.settled)
                }
            }
            if fs.phase == .settled {
                mode = coupleControlled ? .directed : pause(now)
                save()
            } else {
                mode = .flying(fs)
            }

        case .standing(let until, let looking):
            y = floor
            m.lookingAround = looking || near
            if PetLogic.shouldSleep(idleFor: now - lastInteraction, delay: sleepDelay, cursorDistance: dist, scale: sc) {
                fallAsleep()
                m.sleeping = true
                m.lookingAround = false
            } else if now >= until && !near && !still {
                startNext(now: now, scr: scr)
            }

        case .sitting(let until):
            y = floor
            let wakeUp = near || still
            m.sitting = !wakeUp          // stands up when the cursor comes close or something needs attention
            m.lookingAround = near
            if PetLogic.shouldSleep(idleFor: now - lastInteraction, delay: sleepDelay, cursorDistance: dist, scale: sc) {
                fallAsleep()
                m.sleeping = true
                m.sitting = false
                m.lookingAround = false
            } else if now >= until && !near && !still {
                startNext(now: now, scr: scr)
            }

        case .walking(let target, let speed):
            y = floor
            if near || still {
                mode = pause(now)
                m.lookingAround = near
                save()
            } else {
                let dir = PetLogic.direction(from: x, to: target, keeping: m.direction)
                let r = PetLogic.stepToward(x, target: target, speed: speed, dt: dt)
                x = r.x
                m.walking = true
                m.direction = dir
                m.speed = speed / sc      // design pt/s, so the stride matches the ground at any pet size
                if r.arrived {
                    m.walking = false
                    m.speed = 0
                    mode = pause(now)
                    save()
                }
            }

        case .hopping(let start):
            let p = (now - start) / PetLogic.hopDuration
            m.airborne = true
            m.hop = min(p, 1)
            y = floor + PetLogic.hopOffset(progress: p, scale: sc)
            if p >= 1 {
                y = floor
                m.airborne = false
                m.hop = nil
                mode = pause(now)
            }

        case .leaping(let start, let from, let to, let target, let speed, let directed):
            let p = min(1, (now - start) / Self.leapDuration)
            x = from + (to - from) * p
            y = floor + PetGeometry.windowBodyRect.height * 1.15 * 4 * p * (1 - p)
            m.airborne = true
            m.hop = p
            m.direction = to >= from ? 1 : -1
            if p >= 1 {
                y = floor
                m.airborne = false
                m.hop = nil
                if directed && coupleControlled { mode = .directedWalk(target: target, speed: speed) }
                else if coupleControlled { mode = .directed }
                else { mode = directed ? pause(now) : .walking(target: target, speed: speed) }
            }

        case .traveling(let start, let from, let to, let dest):
            let t = (now - start) / PetLogic.travelDuration
            let e = PetLogic.easeInOut(t)
            let vx = to.x - from.x
            x = from.x + vx * e
            y = from.y + (to.y - from.y) * e
            m.walking = true
            if vx != 0 { m.direction = vx > 0 ? 1 : -1 }
            m.speed = abs(vx) / PetLogic.travelDuration / sc
            if t >= 1 {
                x = to.x
                y = to.y
                screen = dest
                m.walking = false
                m.speed = 0
                mode = pause(now)
                save()
            }
        }

        passPartner(now)
        if panel.frame.origin != NSPoint(x: x, y: y) { panel.setFrameOrigin(NSPoint(x: x, y: y)) }
        if AgentCardController.shared.follows(panel) { AgentCardController.shared.update(petFrame: panel.frame) }
        motion = m
        view.motion = m
        retimeIfNeeded()
    }

    private func startNext(now: Double, scr: NSScreen) {
        let plan = PetLogic.plan(x: x, range: range(scr), roaming: roamingEnabled,
                                 multiScreen: lockedDisplay == nil && NSScreen.screens.count > 1, level: prefs.activity,
                                 speedFactor: prefs.walkFactor, scale: sc) { Double.random(in: 0..<1) }
        switch plan.activity {
        case .walk:
            mode = .walking(target: plan.targetX, speed: plan.speed * sc)
        case .lookAround:
            mode = .standing(until: now + plan.duration, looking: true)
        case .rest:
            mode = .sitting(until: now + plan.duration)
        case .hop:
            mode = .hopping(start: now)
            brain?.handle(.hopStart)
        case .travel:
            let others = NSScreen.screens.filter { $0 !== scr }
            guard let dest = others.randomElement() else {
                mode = .standing(until: now + 2, looking: true)
                return
            }
            let r = range(dest)
            let tx = r.lowerBound + CGFloat(Double.random(in: 0.15..<0.85)) * (r.upperBound - r.lowerBound)
            mode = .traveling(start: now, from: CGPoint(x: x, y: y), to: CGPoint(x: tx, y: floorY(dest)), screen: dest)
        }
    }

    // MARK: Mouse (drag / poke)

    private func installMonitors() {
        guard monitors.isEmpty else { return }
        let mask: NSEvent.EventTypeMask = [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .rightMouseDown]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            let t = e.type
            MainActor.assumeIsolated { self?.mouseEvent(t) }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            let t = e.type
            MainActor.assumeIsolated { self?.mouseEvent(t) }
            return e
        }) { monitors.append(l) }
    }

    private func mouseEvent(_ type: NSEvent.EventType) {
        guard panel != nil, isVisible, !suspended else { return }
        let m = NSEvent.mouseLocation
        switch type {
        case .leftMouseDown:
            if PetGeometry.isOverWindowBody(CGPoint(x: m.x - x, y: m.y - y)) {
                pressing = true
                pressPoint = m
            }
        case .leftMouseDragged:
            guard pressing else { return }
            if case .dragging = mode {
                recordSample(m)
                moveDragged(to: m)
            } else if hypot(m.x - pressPoint.x, m.y - pressPoint.y) >= PetLogic.dragThreshold {
                beginDrag(at: m)
            }
        case .leftMouseUp:
            if case .dragging = mode {
                endDrag()
            } else if pressing {
                poke()
            }
            pressing = false
        case .rightMouseDown:
            // Right-click on Pengu: the agent card (a plain click stays a poke).
            if PetGeometry.isOverWindowBody(CGPoint(x: m.x - x, y: m.y - y)) {
                touch()
                if isPrimary { AgentCardController.shared.toggle() }
            }
        default: break
        }
    }

    private func poke() {
        let wasAsleep = isSleeping
        touch()
        if wasAsleep { wake() }
        brain?.handle(.poke)
        partnerPet?.partnerPoked()
        if let role = coupleRole, !coupleControlled {
            let count = pokes.record(at: CACurrentMediaTime())
            if role == .her { CoupleDirector.shared.trigger(.pokeHer) }
            else if pokes.isMany(count) { pokes.reset(); CoupleDirector.shared.trigger(.manyPokesHim) }
            else { CoupleDirector.shared.trigger(.pokeHim) }
        }
        // Like Coucou: a click on the pet opens / closes the agent card (the poke reaction still plays).
        if isPrimary { AgentCardController.shared.toggle() }
        RecapCardController.shared.petInteracted()   // Recap: once-a-day evening card
    }

    private func beginDrag(at m: CGPoint) {
        let wasAsleep = isSleeping
        touch()
        if wasAsleep { wake() }
        grab = CGVector(dx: pressPoint.x - x, dy: pressPoint.y - y)
        mode = .dragging
        dragSamples = []
        recordSample(pressPoint)
        brain?.handle(.pickedUp)
        RecapCardController.shared.petInteracted()   // Recap: once-a-day evening card
        moveDragged(to: m)
    }

    private func moveDragged(to m: CGPoint) {
        guard let s = nearestScreen(m) else { return }
        screen = s
        let o = PetLogic.clampDragOrigin(CGPoint(x: m.x - grab.dx, y: m.y - grab.dy), panelSize: panelSize,
                                         visibleFrame: s.visibleFrame, margin: PetLogic.dragMargin, floorY: floorY(s))
        x = o.x
        y = o.y
        panel?.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func endDrag() {
        touch()
        recordSample(NSEvent.mouseLocation)
        let now = CACurrentMediaTime()
        let vel = PetLogic.releaseVelocity(samples: dragSamples, now: now)
        dragSamples = []
        let speed = hypot(vel.dx, vel.dy) / sc      // design pt/s: a bigger pet needs a proportionally faster flick
        guard let s = screen else { brain?.handle(.dropped()); mode = pause(now); return }
        let height = max(0, y - floorY(s)) / sc
        if PetLogic.classifyRelease(speed: speed) != .drop {
            brain?.handle(.thrown(velocity: CGVector(dx: vel.dx / sc, dy: vel.dy / sc)))
            mode = .flying(FlightState(x: x, y: y, velocity: vel, bounds: flightBounds(s), scale: sc))
        } else {
            brain?.handle(.dropped(height: height, speed: speed))
            if y > floorY(s) + 1 {
                mode = .falling(v: 0)
            } else {
                y = floorY(s)
                mode = pause(now)
            }
        }
        save()
    }

    // MARK: Observers

    private func installObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true
        let ws = NSWorkspace.shared.notificationCenter
        let dc = DistributedNotificationCenter.default()
        func add(_ c: NotificationCenter, _ name: Notification.Name, _ f: @escaping @MainActor (PetController) -> Void) {
            observers.append((c, c.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { if let self { f(self) } }
            }))
        }
        add(ws, NSWorkspace.screensDidSleepNotification) { $0.screenOff = true; $0.applyRunState() }
        add(ws, NSWorkspace.screensDidWakeNotification) { $0.screenOff = false; $0.resumed() }
        add(dc, Notification.Name("com.apple.screenIsLocked")) { $0.locked = true; $0.applyRunState() }
        add(dc, Notification.Name("com.apple.screenIsUnlocked")) { $0.locked = false; $0.resumed() }
        add(.default, NSApplication.didChangeScreenParametersNotification) { $0.screensChanged() }
    }

    private func resumed() {
        lastInteraction = CACurrentMediaTime()
        applyRunState()
    }
}
