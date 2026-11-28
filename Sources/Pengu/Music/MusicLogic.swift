import Foundation

// Pure logic for "dance to music": no AppKit, no CoreAudio, no clocks. The watcher (MusicWatcher.swift) feeds it
// player states and the "audio is running" flag with timestamps; the brain asks the dance cycle what to do each frame.
// Tests: Tests/test-music.sh.

/// Preference keys (plain UserDefaults, `pengu.pref.*`).
enum MusicPrefs {
    static let danceKey = "pengu.pref.musicDance"
    static let anyAudioKey = "pengu.pref.musicAnyAudio"
    static let beatKey = "pengu.pref.musicBeat"
    static let grooveKey = "pengu.pref.musicGroove"
    /// "Groove while walking and resting": default on. A small additive beat / sway layer on the calm poses while music plays
    /// (needs "Dance to music"; read live by the brain every frame).
    static func grooveEnabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: grooveKey) as? Bool ?? true }
    /// "Dance to the beat": default on. Needs "Dance to music"; listens to the system output only while music plays.
    static func beatEnabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: beatKey) as? Bool ?? true }
    /// "Dance to music": default on.
    static func danceEnabled(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: danceKey) as? Bool ?? true }
    /// "Also dance to any audio (browser, video...)": default OFF. The CoreAudio check cannot tell music from a silent
    /// call or a video, so the safe default is Music.app and Spotify only.
    static func anyAudio(_ d: UserDefaults = .standard) -> Bool { d.object(forKey: anyAudioKey) as? Bool ?? false }
}

enum MusicPlayer: String, CaseIterable, Sendable {
    case music = "Music"
    case spotify = "Spotify"
}

enum MusicSource: Equatable, Sendable {
    case none
    case player(MusicPlayer)
    case audio

    var isPlaying: Bool { self != .none }

    /// Text for the panel status line.
    var statusText: String {
        switch self {
        case .none: return "No music"
        case .player(let p): return "Playing: \(p.rawValue)"
        case .audio: return "Playing: audio from this Mac"
        }
    }
}

/// What the watcher currently believes about music, with debounce. Time is passed in (seconds, any monotonic clock).
struct MusicLogic {
    struct Config: Sendable {
        var enabled = true
        /// Also use the generic "output device is running" signal.
        var anyAudio = false
        /// Seconds of sustained audio before the generic signal counts (system sounds and notifications are shorter).
        var audioOnDelay = 1.5
        /// Seconds without audio before the generic signal stops counting (CoreAudio keeps the device running a while).
        var audioOffDelay = 2.0
        /// After a player stops or pauses, the generic signal is ignored for this long (the device is still running
        /// for its own tail), and the on-debounce restarts after it.
        var playerStopTail = 4.0
    }

    var config: Config
    private var playing: [MusicPlayer: Bool] = [:]
    private var lastStarted: MusicPlayer?
    private var audioRunning = false
    private var audioSince: Double?      // audio has been running since
    private var silentSince: Double?     // audio has been silent since
    private var audioActive = false
    private var tailUntil = -Double.infinity

    init(config: Config = Config()) { self.config = config }

    /// A player reported its state (notification, or the app quitting = false).
    mutating func setPlayer(_ p: MusicPlayer, playing isPlaying: Bool, now: Double) {
        let was = playing[p] ?? false
        playing[p] = isPlaying
        if isPlaying && !was { lastStarted = p }
        if was && !isPlaying {
            tailUntil = now + config.playerStopTail
            audioActive = false
            audioSince = nil
        }
    }

    /// The generic CoreAudio signal.
    mutating func setAudio(running: Bool, now: Double) {
        guard running != audioRunning else { return }
        audioRunning = running
        if running { audioSince = audioSince ?? now; silentSince = nil }
        else { silentSince = silentSince ?? now }
    }

    /// Current verdict. Player state always wins over the generic signal; the generic signal only counts when enabled
    /// by `anyAudio`, after the on-debounce, and outside a player's stop tail.
    mutating func evaluate(now: Double) -> MusicSource {
        guard config.enabled else { reset(); return .none }
        let active = MusicPlayer.allCases.filter { playing[$0] == true }
        if !active.isEmpty {
            return .player(lastStarted.flatMap { active.contains($0) ? $0 : nil } ?? active[0])
        }
        guard config.anyAudio else { audioActive = false; return .none }
        if now < tailUntil { audioActive = false; audioSince = audioRunning ? tailUntil : nil; return .none }
        if audioRunning {
            if let s = audioSince, now - s >= config.audioOnDelay { audioActive = true }
        } else if let s = silentSince, now - s >= config.audioOffDelay {
            audioActive = false; audioSince = nil
        }
        return audioActive ? .audio : .none
    }

    mutating func reset() {
        playing = [:]; lastStarted = nil
        audioSince = nil; silentSince = nil; audioActive = false; tailUntil = -.infinity
        audioRunning = false
    }
}

/// One CoreAudio process object (macOS 14.2+): who is it and is it currently running output.
struct AudioProcessInfo: Equatable, Sendable {
    var pid: Int32
    var runningOutput: Bool
    var bundleID: String? = nil
}

/// Decision for the "any audio" signal from the per-process list: audio counts only when some process other than Pengu
/// itself (and other than obvious system plumbing) is running output. This keeps Pengu's own sound effects (and a warm
/// engine that holds the output device open) from looking like music.
enum AnyAudioDecision {
    /// Bundle ids that are audio plumbing, not media (matched exactly or by prefix).
    static let ignoredBundleIDs: [String] = ["com.apple.audio.", "com.apple.coreaudiod"]

    static func isIgnored(_ p: AudioProcessInfo, ownPID: Int32) -> Bool {
        if p.pid == ownPID || p.pid <= 0 { return true }
        if let b = p.bundleID, ignoredBundleIDs.contains(where: { b == $0 || b.hasPrefix($0) }) { return true }
        return false
    }

    static func othersRunningOutput(_ procs: [AudioProcessInfo], ownPID: Int32) -> Bool {
        procs.contains { $0.runningOutput && !isIgnored($0, ownPID: ownPID) }
    }
}

/// Turns "music is on" into repeated dance clips with pauses, so Pengu does not dance non-stop.
/// The brain passes `eligible` (calm, awake, no card, no scene...) every frame and plays/stops the clip on the action.
struct MusicDanceCycle {
    enum Action: Equatable { case none, start, stop }
    enum Phase: Equatable { case idle, waiting(Double), dancing(Double), resting(Double) }

    var danceDuration: Double
    var firstDelay = 0.7
    var pauseRange: ClosedRange<Double> = 2.5...6.0
    private(set) var phase: Phase = .idle
    private let random: () -> Double

    init(danceDuration: Double, random: @escaping () -> Double) {
        self.danceDuration = danceDuration
        self.random = random
    }

    /// The fixed clip was started by the brain while the beat dance faded out: continue the normal cycle from "dancing".
    mutating func resumeDancing() { phase = .dancing(0) }
    /// Beat dance took over: forget the fixed-dance cycle state.
    mutating func resetIdle() { phase = .idle }

    var isDancing: Bool { if case .dancing = phase { return true } else { return false } }

    private mutating func pause() -> Phase {
        .resting(pauseRange.lowerBound + random() * (pauseRange.upperBound - pauseRange.lowerBound))
    }

    mutating func tick(dt: Double, musicOn: Bool, eligible: Bool) -> Action {
        guard musicOn else {
            let was = isDancing
            phase = .idle
            return was ? .stop : .none
        }
        guard eligible else {
            // Something else took over: abandon a running dance, keep a pause, hold a start delay.
            if isDancing { phase = pause(); return .stop }
            if case .waiting = phase { phase = .idle }
            return .none
        }
        switch phase {
        case .idle:
            phase = .waiting(firstDelay)
        case .waiting(let left):
            if left - dt <= 0 { phase = .dancing(0); return .start }
            phase = .waiting(left - dt)
        case .dancing(let t):
            if t + dt >= danceDuration { phase = pause() } else { phase = .dancing(t + dt) }
        case .resting(let left):
            if left - dt <= 0 { phase = .dancing(0); return .start }
            phase = .resting(left - dt)
        }
        return .none
    }
}

/// The one flag the brain reads. Written by `MusicWatcher` on the main actor.
@MainActor
final class MusicSignal {
    static let shared = MusicSignal()
    var source: MusicSource = .none
    var isPlaying: Bool { source.isPlaying }
}
