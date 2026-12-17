import AVFoundation
import CoreAudio
import Foundation

/// The one place Pengu's sound effects are played from. Other code only calls `observe(_:)`, `agentTrigger`-style hooks
/// (`clipStarted`, `walkFrame`) or `preview`. The rules (cooldowns, gating) live in `SoundLogic.swift`.
///
/// Playback: sounds are synthesized once (SoundSynth) and played through a private AVAudioEngine that is kept WARM: it
/// starts on the first pet event (or Preview) and keeps running while Pengu is awake, sounds are on and the Mac is not
/// muted, so a sound never pays engine start-up latency (late) or has its first samples clipped (cut off). The four
/// player nodes are primed with a short silent buffer and left playing. The engine stops after `idleTimeout` (90 s)
/// without activity, when Pengu sleeps, sounds are switched off, the Mac is muted, and is rebuilt right away on an output
/// device change. A sound scheduled right after a (re)start gets a 25 ms host-time lead. The music watcher's any-audio
/// check is per process and ignores Pengu, so a warm engine does not look like music. The warm/idle rules are pure
/// (`SoundWarmPolicy`, `NodePicker` in SoundLogic.swift). Silent while the Mac output is muted, while music plays (Music /
/// Spotify notices, or any audio when the user enabled that), while Pengu sleeps, in quiet hours, or when switched off.
@MainActor
final class SoundCenter {
    static let shared = SoundCenter()

    private var gate = SoundGate()
    private var steps = StepDetector()
    private var policy = SoundWarmPolicy()
    private var engine: AVAudioEngine?
    private var nodes: [AVAudioPlayerNode] = []
    private var nodeBusy: [Double] = []
    private var engineStartedAt: Double?
    private var buffers: [String: AVAudioPCMBuffer] = [:]
    private var tickTimer: Timer?
    private var configObserver: NSObjectProtocol?
    private var lastWarmCheck = -Double.infinity
    private let clock = { ProcessInfo.processInfo.systemUptime }
    private let format = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)!

    private init() {}

    // MARK: hooks

    /// Any pet event (called at the top of PenguinBrain.handle).
    func observe(_ event: PetEvent, pitch: Double = 1) {
        policy.noteActivity(now: clock())
        warmUpIfNeeded()
        guard let cue = SoundEvents.cue(for: event) else { return }
        play(cue, pitch: pitch)
    }

    /// A reaction clip started on its own (automatic or idle). Preview clips arrive through `observe(.react)`.
    func clipStarted(_ name: String, pitch: Double = 1) { play(.clip(name), pitch: pitch) }

    /// Called every frame by the brain: tiny footstep taps on foot landings (off unless the preference is on).
    func walkFrame(stepPhase: Double, walking: Bool) {
        if walking { policy.noteActivity(now: clock()) }   // walking is activity (keeps a running engine warm; never starts one)
        let landed = steps.update(phase: stepPhase, walking: walking)
        if landed, UserDefaults.standard.object(forKey: SoundPrefs.stepsKey) as? Bool == true { play(.footstep) }
    }

    /// `pitch` is the couple voice multiplier (1 = the normal sound).
    func play(_ cue: SoundCue, pitch: Double = 1) {
        guard let (id, gain) = SoundMap.sound(for: cue) else { return }
        let prefs = SoundPrefs.load()
        let decision = gate.request(id, gain: gain, now: clock(), prefs: prefs, env: environment())
        if case .play(let g) = decision { start(id, gain: g, pitch: pitch) }
    }

    /// Panel "Preview" buttons: plays regardless of switches, cooldowns, sleep, music and quiet hours (volume still applies).
    func preview(_ category: SoundCategory) {
        let seq: [(SoundID, Double)]
        switch category {
        case .agent: seq = [(.chime, 0), (.attention, 1.1), (.blip, 1.9)]
        case .pet: seq = [(.chirp, 0), (.pop, 0.7)]
        case .effects: seq = [(.whoosh, 0), (.thud, 0.55)]
        }
        let vol = SoundPrefs.load().volume
        policy.force(now: clock())
        _ = ensureEngine()
        for (id, delay) in seq {
            let g = SoundMap.clamp01(vol * id.baseGain)
            if delay == 0 { start(id, gain: g) } else {
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { self.policy.force(now: self.clock()); self.start(id, gain: g) } }
            }
        }
    }

    // MARK: environment

    private func environment() -> SoundEnv {
        var e = SoundEnv()
        e.macMuted = Self.outputMuted()
        e.sleeping = PetController.shared.isSleeping
        e.musicPlaying = MusicWatcher.shared.source.isPlaying
        let c = Calendar.current.dateComponents([.hour, .minute], from: Date())
        e.minuteOfDay = (c.hour ?? 12) * 60 + (c.minute ?? 0)
        return e
    }

    /// True when the default output device is muted or its volume is zero (devices without those controls count as audible).
    nonisolated static func outputMuted() -> Bool {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr, dev != 0 else { return false }
        var mute = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyMute, mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(dev, &mute) {
            var m: UInt32 = 0; var sz = UInt32(MemoryLayout<UInt32>.size)
            if AudioObjectGetPropertyData(dev, &mute, 0, nil, &sz, &m) == noErr, m != 0 { return true }
        }
        var vol = AudioObjectPropertyAddress(mSelector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                                             mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
        if AudioObjectHasProperty(dev, &vol) {
            var v: Float32 = 1; var sz = UInt32(MemoryLayout<Float32>.size)
            if AudioObjectGetPropertyData(dev, &vol, 0, nil, &sz, &v) == noErr, v <= 0.001 { return true }
        }
        return false
    }

    // MARK: playback

    private func buffer(_ id: SoundID, pitch: Double = 1) -> AVAudioPCMBuffer? {
        let key = "\(id.rawValue)@\(Int((pitch * 100).rounded()))"
        if let b = buffers[key] { return b }
        let s = SoundSynth.samples(for: id, pitch: pitch)
        guard !s.isEmpty, let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(s.count)) else { return nil }
        b.frameLength = AVAudioFrameCount(s.count)
        s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
        buffers[key] = b
        return b
    }

    /// Everything the warm policy needs, from live prefs and the system.
    private func warmInputs() -> WarmInputs {
        let p = SoundPrefs.load(), env = environment()
        var w = WarmInputs()
        w.soundsOn = p.enabled && (p.agent || p.pet || p.effects)
        w.volumeOn = p.volume > 0.001
        w.macMuted = env.macMuted; w.sleeping = env.sleeping; w.musicPlaying = env.musicPlaying
        w.quietHours = p.quiet.contains(minuteOfDay: env.minuteOfDay)
        return w
    }

    /// Pre-warm on pet activity (throttled to once a second while the engine is down).
    private func warmUpIfNeeded() {
        if let e = engine, e.isRunning { return }
        let now = clock()
        guard now - lastWarmCheck >= 1, policy.mayAttemptStart(now: now) else { return }
        lastWarmCheck = now
        if policy.shouldRun(now: now, warmInputs()) { _ = ensureEngine() }
    }

    private func ensureEngine() -> AVAudioEngine? {
        if let e = engine, e.isRunning { return e }
        let now = clock()
        guard policy.mayAttemptStart(now: now) else { return nil }
        stopEngine()
        let e = AVAudioEngine()
        var list: [AVAudioPlayerNode] = []
        for _ in 0..<4 {
            let n = AVAudioPlayerNode()
            e.attach(n); e.connect(n, to: e.mainMixerNode, format: format)
            list.append(n)
        }
        startTick()
        do { try e.start() } catch {
            PenguLog.write("sound engine failed (retry in \(Int(SoundWarmPolicy.retryBackoff)) s): \(error.localizedDescription)")
            policy.startFailed(now: now)
            return nil
        }
        policy.startSucceeded()
        // Prime: a short silent buffer on every node, left playing, so the first real sound starts with no wake-up.
        let frames = AVAudioFrameCount(SoundSynth.sampleRate * 0.02)
        if let sil = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) {
            sil.frameLength = frames
            sil.floatChannelData![0].update(repeating: 0, count: Int(frames))
            for n in list { n.scheduleBuffer(sil, at: nil, options: [], completionHandler: nil); n.play() }
        }
        engine = e; nodes = list; nodeBusy = Array(repeating: 0, count: list.count); engineStartedAt = now
        configObserver = NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: e, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.configurationChanged() }
        }
        return e
    }

    /// Output device changed (or the engine was stopped by the system): rebuild now when warm, else on the next need.
    private func configurationChanged() {
        stopEngine()
        let now = clock()
        if policy.shouldRun(now: now, warmInputs()) { _ = ensureEngine() } else { shutdown() }
    }

    /// Stops the engine only (the maintenance timer keeps running so a failed start is retried).
    private func stopEngine() {
        if let o = configObserver { NotificationCenter.default.removeObserver(o); configObserver = nil }
        for n in nodes { n.stop() }
        engine?.stop()
        engine = nil; nodes = []; nodeBusy = []; engineStartedAt = nil
    }

    private func shutdown() {
        tickTimer?.invalidate(); tickTimer = nil
        stopEngine()
    }

    /// Every 2 s while an engine (or a pending retry) exists: stop when it should not run any more, retry a failed start.
    private func startTick() {
        guard tickTimer == nil else { return }
        let t = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = self.clock()
                if !self.policy.shouldRun(now: now, self.warmInputs()) { self.shutdown(); return }
                if self.engine?.isRunning != true { _ = self.ensureEngine() }
            }
        }
        t.tolerance = 0.5
        RunLoop.main.add(t, forMode: .common)
        tickTimer = t
    }

    private func start(_ id: SoundID, gain: Double, pitch: Double = 1) {
        guard let buf = buffer(id, pitch: pitch) else { return }
        policy.noteActivity(now: clock())
        guard ensureEngine() != nil, !nodes.isEmpty else {
            PenguLog.write("sound \(id.rawValue) dropped: engine not running")
            return
        }
        let now = clock()
        guard let pick = NodePicker.pick(busyUntil: nodeBusy, now: now, isStep: id == .step) else { return }
        let node = nodes[pick.index]
        if pick.steal { node.stop() }
        node.volume = Float(gain)
        let lead = pick.steal ? 0 : SoundWarmPolicy.lead(engineAge: engineStartedAt.map { now - $0 })
        var when: AVAudioTime?
        if lead > 0 { when = AVAudioTime(hostTime: mach_absolute_time() + AVAudioTime.hostTime(forSeconds: lead)) }
        node.scheduleBuffer(buf, at: when, options: [], completionHandler: nil)
        if !node.isPlaying { node.play() }
        nodeBusy[pick.index] = now + lead + Double(buf.frameLength) / SoundSynth.sampleRate
    }
}
