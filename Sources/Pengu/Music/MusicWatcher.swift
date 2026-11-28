import AppKit
import CoreAudio
import Foundation

/// Detects music without private APIs and without permission prompts.
/// (a) Distributed notifications from Music.app (`com.apple.Music.playerInfo`) and Spotify
///     (`com.spotify.client.PlaybackStateChanged`), both carry "Player State" = Playing / Paused / Stopped.
/// (b) Optional generic fallback: CoreAudio per-process `IsRunningOutput` (any process but Pengu), falling back to
///     `kAudioDevicePropertyDeviceIsRunningSomewhere` on the default output device; polled every 2 s, only while "any audio" is enabled. Debounce lives in `MusicLogic`.
/// While "Dance to music" is off nothing is observed and no timer runs.
@MainActor
final class MusicWatcher: ObservableObject {
    static let shared = MusicWatcher()

    @Published private(set) var source: MusicSource = .none
    var statusText: String { MusicPrefs.danceEnabled() ? source.statusText : "Off" }

    private var logic = MusicLogic()
    private var observers: [(center: DistributedNotificationCenter, token: NSObjectProtocol)] = []
    private var timer: Timer?
    private var defaultsToken: NSObjectProtocol?
    private let clock = { ProcessInfo.processInfo.systemUptime }

    private static let notifications: [(name: String, player: MusicPlayer)] = [
        ("com.apple.Music.playerInfo", .music),
        ("com.spotify.client.PlaybackStateChanged", .spotify),
    ]
    private static let bundleIDs: [MusicPlayer: String] = [.music: "com.apple.Music", .spotify: "com.spotify.client"]

    func start() {
        guard defaultsToken == nil else { return }
        defaultsToken = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyPrefs() }
        }
        applyPrefs()
    }

    /// Starts or stops observing according to the two preferences.
    func applyPrefs() {
        var c = logic.config
        c.enabled = MusicPrefs.danceEnabled()
        c.anyAudio = MusicPrefs.anyAudio()
        let wasEnabled = logic.config.enabled
        logic.config = c
        if c.enabled {
            if observers.isEmpty { observe() }
            if timer == nil {
                let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
                    MainActor.assumeIsolated { self?.poll() }
                }
                t.tolerance = 0.5
                RunLoop.main.add(t, forMode: .common)
                timer = t
            }
            if !wasEnabled { poll() }
        } else {
            for o in observers { o.center.removeObserver(o.token) }
            observers = []
            timer?.invalidate(); timer = nil
            logic.reset()
            publish(.none)
        }
        BeatListener.shared.refresh()
    }

    private func observe() {
        let center = DistributedNotificationCenter.default()
        for (name, player) in Self.notifications {
            let token = center.addObserver(forName: Notification.Name(name), object: nil, queue: .main) { [weak self] note in
                let state = note.userInfo?["Player State"] as? String
                MainActor.assumeIsolated { self?.playerReported(player, state: state) }
            }
            observers.append((center, token))
        }
    }

    private func playerReported(_ p: MusicPlayer, state: String?) {
        // "Playing" only; Paused / Stopped / anything else means not playing.
        logic.setPlayer(p, playing: state?.lowercased() == "playing", now: clock())
        publish(logic.evaluate(now: clock()))
    }

    /// Every 2 s: a quit player cannot be playing (no notification arrives when it is killed), then the audio signal.
    private func poll() {
        let now = clock()
        for p in MusicPlayer.allCases {
            if let id = Self.bundleIDs[p], NSRunningApplication.runningApplications(withBundleIdentifier: id).isEmpty {
                logic.setPlayer(p, playing: false, now: now)
            }
        }
        if logic.config.anyAudio { logic.setAudio(running: Self.anyAudioRunning(), now: now) }
        else { logic.setAudio(running: false, now: now) }
        publish(logic.evaluate(now: now))
    }

    private func publish(_ s: MusicSource) {
        guard s != source else { return }
        source = s
        MusicSignal.shared.source = s
        BeatListener.shared.refresh()
    }

    /// Audio from any process other than Pengu: per-process CoreAudio check (macOS 14.2+), so Pengu's own sound effects
    /// never count. Falls back to the device-level check when the process list cannot be read.
    nonisolated static func anyAudioRunning() -> Bool {
        if let procs = audioProcesses() {
            return AnyAudioDecision.othersRunningOutput(procs, ownPID: ProcessInfo.processInfo.processIdentifier)
        }
        return defaultOutputRunning()
    }

    /// `kAudioHardwarePropertyProcessObjectList` with pid, running-output flag and bundle id of each; nil when unavailable.
    nonisolated static func audioProcesses() -> [AudioProcessInfo]? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyProcessObjectList,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &addr, 0, nil, &size) == noErr else { return nil }
        let count = Int(size) / MemoryLayout<AudioObjectID>.size
        if count == 0 { return [] }
        var ids = [AudioObjectID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(system, &addr, 0, nil, &size, &ids) == noErr else { return nil }
        var out: [AudioProcessInfo] = []
        for id in ids.prefix(Int(size) / MemoryLayout<AudioObjectID>.size) {
            var pidAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyPID,
                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var pid: Int32 = 0; var sz = UInt32(MemoryLayout<Int32>.size)
            guard AudioObjectGetPropertyData(id, &pidAddr, 0, nil, &sz, &pid) == noErr else { continue }
            var runAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyIsRunningOutput,
                                                     mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var run: UInt32 = 0; sz = UInt32(MemoryLayout<UInt32>.size)
            guard AudioObjectGetPropertyData(id, &runAddr, 0, nil, &sz, &run) == noErr else { continue }
            var bundle: String?
            var bAddr = AudioObjectPropertyAddress(mSelector: kAudioProcessPropertyBundleID,
                                                   mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
            var cf: Unmanaged<CFString>?; sz = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
            if AudioObjectGetPropertyData(id, &bAddr, 0, nil, &sz, &cf) == noErr, let c = cf { bundle = c.takeRetainedValue() as String }
            out.append(AudioProcessInfo(pid: pid, runningOutput: run != 0, bundleID: bundle))
        }
        return out
    }

    /// `kAudioDevicePropertyDeviceIsRunningSomewhere` of the default output device. False on any error.
    nonisolated static func defaultOutputRunning() -> Bool {
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &device) == noErr,
              device != 0 else { return false }
        var running: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceIsRunningSomewhere,
                                          mScope: kAudioObjectPropertyScopeGlobal,
                                          mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(device, &addr, 0, nil, &size, &running) == noErr else { return false }
        return running != 0
    }
}
