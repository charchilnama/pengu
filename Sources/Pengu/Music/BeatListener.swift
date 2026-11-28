import Foundation

/// Owns the audio tap's lifetime. The tap (and with it the orange capture indicator) exists only while
/// "Dance to music" AND "Dance to the beat" are on AND music is detected as playing; it is torn down immediately when
/// music stops or either pref is turned off. On any failure the pet keeps the simple fixed dance.
@MainActor
final class BeatListener: ObservableObject {
    static let shared = BeatListener()

    enum Status: Equatable {
        case off                       // pref off
        case idle                      // on, no music playing (no capture)
        case waiting                   // tap starting / no sound heard yet (permission prompt may be showing)
        case noSound                   // tap running but only silence for a while (permission denied looks like this)
        case finding                   // hearing music, no steady beat yet
        case locked(Int)               // BPM
        case unavailable               // could not create the tap
    }

    @Published private(set) var status: Status = .idle
    var statusText: String {
        switch status {
        case .off: return "Off"
        case .idle: return "Starts when music plays"
        case .waiting: return "Waiting for permission"
        case .noSound: return "Waiting for permission (or the sound is off)"
        case .finding: return "Listening for the beat..."
        case .locked(let bpm): return "Listening for the beat: \(bpm) BPM"
        case .unavailable: return "Not available, using the simple dance"
        }
    }

    private var tap: BeatTap?
    private var timer: Timer?
    private var failedAt = -Double.infinity
    private let clock = { ProcessInfo.processInfo.systemUptime }

    /// Called whenever prefs or the music signal change.
    func refresh() {
        let want = MusicPrefs.danceEnabled() && MusicPrefs.beatEnabled() && MusicSignal.shared.isPlaying
        if want {
            if tap == nil {
                guard clock() - failedAt > 15 else { return }     // do not hammer a failing / denied tap
                let t = BeatTap()
                do {
                    try t.start()
                    tap = t
                    status = .waiting
                    startTimer()
                } catch {
                    t.stop()
                    failedAt = clock()
                    status = .unavailable
                }
            }
        } else {
            stopTap()
            status = MusicPrefs.danceEnabled() && MusicPrefs.beatEnabled() ? .idle : .off
        }
    }

    private func stopTap() {
        timer?.invalidate(); timer = nil
        tap?.stop(); tap = nil
        BeatSignal.shared.clear()
    }

    private func startTimer() {
        guard timer == nil else { return }
        let t = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        t.tolerance = 0.2
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func tick() {
        guard let tap else { return }
        let now = clock()
        // output device changed (headphones, AirPlay ...): rebuild the tap on the new device
        if let dev = BeatTap.defaultOutputDevice(), let uid = BeatTap.uid(of: dev), uid != tap.outputUID {
            stopTap(); failedAt = -.infinity; refresh(); return
        }
        let h = tap.heardSilenceFor(now: now)
        let s = BeatSignal.shared.snapshot()
        let next: Status
        if h.sinceSound.isInfinite { next = h.sinceStart > 6 ? .noSound : .waiting }
        else if s.confidence >= 0.5 && s.bpm > 0 && now - s.stamp < 1 { next = .locked(Int(s.bpm.rounded())) }
        else { next = .finding }
        if next != status { status = next }
    }
}
