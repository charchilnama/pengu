import Accelerate
import Foundation

// Beat analysis for "Dance to the beat". Pure: no AppKit, no CoreAudio, no clocks, Foundation + Accelerate only.
// Mono float samples go in (any chunk size, with the time of the end of the chunk on whatever clock the caller uses);
// a small `BeatState` comes out. Analysis is hop based (512 samples, FFT 2048) and allocation free after init, so it can
// run on the audio IO thread (measured cost in Tests/test-beat.sh) or on any serial queue.
//
// Pipeline per hop:  FFT magnitudes -> log-compressed half-wave spectral flux (low band 30-150 Hz weighted most, the
// rest adds a little) = onset function (ODF).  Every ~0.25 s: autocorrelation of the last 6 s of ODF -> tempo in
// 60-180 BPM (score = a(t) + 0.5 a(2t), a broad prior around 120 BPM settles half/double ambiguity, parabolic
// refinement), then a comb filter over recent beats finds the phase; the beat grid is nudged, not jumped.
// Tests: Tests/test-beat.sh.

/// What the dance needs to know, 30 times a second.
struct BeatState: Sendable, Equatable {
    /// Estimated tempo (60...180), 0 until the first estimate.
    var bpm = 0.0
    /// 0...1: how periodic the music is right now (0 for silence / noise). ~0.5+ is a usable lock.
    var confidence = 0.0
    /// Time (analyzer clock, seconds) of the most recent grid beat at `stamp`.
    var lastBeatTime = 0.0
    /// Time this snapshot was made (analyzer clock).
    var stamp = 0.0
    /// Smoothed overall loudness 0...1 (self-normalising, 0 for silence).
    var energy = 0.0
    /// Smoothed bass level 0...1 (self-normalising).
    var bass = 0.0
    /// Strong bass onsets so far (monotonic) with the time and strength 0...1 of the latest.
    var hitCount = 0
    var hitStrength = 0.0
    var hitTime = 0.0

    static let none = BeatState()

    /// Beats elapsed since `lastBeatTime` at `now` (>= 0 for now >= lastBeatTime), fractional.
    func beatsSince(_ now: Double) -> Double { bpm > 0 ? (now - lastBeatTime) * bpm / 60 : 0 }
    /// Beat phase 0..<1 at `now` (0 = on the beat).
    func phase(at now: Double) -> Double {
        guard bpm > 0 else { return 0 }
        let b = beatsSince(now)
        return b - floor(b)
    }
}

/// Thread-safe latest snapshot: written by the analysis (audio / analysis queue), polled by the brain at 30 fps on the
/// main actor. The lock is held for a few nanoseconds (a struct copy); nothing allocates.
final class BeatSignal: @unchecked Sendable {
    static let shared = BeatSignal()
    private let lock = NSLock()
    private var state = BeatState.none
    private var live = false
    func publish(_ s: BeatState) { lock.lock(); state = s; live = true; lock.unlock() }
    func snapshot() -> BeatState { lock.lock(); defer { lock.unlock() }; return state }
    /// True once a tap delivered analysis since the last `clear()`.
    var isLive: Bool { lock.lock(); defer { lock.unlock() }; return live }
    func clear() { lock.lock(); state = .none; live = false; lock.unlock() }
}

final class BeatAnalyzer: @unchecked Sendable {
    static let fftSize = 2048
    static let hop = 512
    /// Frame time offset: the flux peak for a transient shows up this many seconds after the transient (window centre
    /// timestamping); calibrated with the synthetic click track in Tests/test-beat.sh.
    var onsetDelay = -0.008

    let sampleRate: Double
    let odfRate: Double
    private let n = BeatAnalyzer.fftSize
    private let hop = BeatAnalyzer.hop
    private let log2n: vDSP_Length = 11
    private let fft: FFTSetup
    private let ring: UnsafeMutablePointer<Float>       // last fftSize samples (circular)
    private let lin: UnsafeMutablePointer<Float>        // linearised frame
    private let window: UnsafeMutablePointer<Float>
    private let re: UnsafeMutablePointer<Float>
    private let im: UnsafeMutablePointer<Float>
    private let mag: UnsafeMutablePointer<Float>
    private let prevLog: UnsafeMutablePointer<Float>
    private var ringPos = 0
    private var pending = 0
    private var total = 0

    private let kLow0: Int, kLow1: Int, kHi1: Int
    private let cap: Int                                 // ODF ring capacity (frames)
    private let odf: UnsafeMutablePointer<Float>
    private let odfLin: UnsafeMutablePointer<Float>
    private let acf: UnsafeMutablePointer<Float>
    private var odfHead = 0                              // next write index
    private var frames = 0                               // total frames so far
    private var lastFrameTime = 0.0

    // onset / hits
    private var low1: Float = 0, low2: Float = 0
    private var lowMean: Float = 0, lowVar: Float = 0, lowPeak: Float = 0
    private var hitCount = 0, hitStrength = 0.0, hitTime = -1e9
    // levels
    private var eSmooth = 0.0, bSmooth = 0.0, ePeak = 0.0, bPeak = 0.0
    private var silentFrames = 0
    // tempo / phase
    private var bpm = 0.0
    private var conf = 0.0
    private var cand = 0.0, candRuns = 0
    private var anchor = 0.0, haveAnchor = false
    private var sinceEstimate = 0
    private let estimateEvery: Int
    private let acfWindow: Int
    private let lagMin: Int, lagMax: Int
    private var latest = BeatState()

    var state: BeatState { latest }

    init(sampleRate: Double) {
        self.sampleRate = sampleRate
        odfRate = sampleRate / Double(BeatAnalyzer.hop)
        let nn = BeatAnalyzer.fftSize
        fft = vDSP_create_fftsetup(11, FFTRadix(kFFTRadix2))!
        func alloc(_ c: Int) -> UnsafeMutablePointer<Float> {
            let p = UnsafeMutablePointer<Float>.allocate(capacity: c); p.initialize(repeating: 0, count: c); return p
        }
        ring = alloc(nn); lin = alloc(nn); window = alloc(nn)
        re = alloc(nn / 2); im = alloc(nn / 2); mag = alloc(nn / 2); prevLog = alloc(nn / 2)
        vDSP_hann_window(window, vDSP_Length(nn), Int32(vDSP_HANN_NORM))
        let binHz = sampleRate / Double(nn)
        kLow0 = max(1, Int((30 / binHz).rounded()))
        kLow1 = max(kLow0 + 2, Int((150 / binHz).rounded()))
        kHi1 = min(nn / 2 - 1, Int((9000 / binHz).rounded()))
        cap = Int(odfRate * 8) + 8
        odf = alloc(cap); odfLin = alloc(cap)
        lagMin = Int((odfRate * 60 / 180).rounded(.down)) - 1
        lagMax = Int((odfRate * 60 / 60).rounded(.up)) + 1
        acf = alloc(2 * lagMax + 4)
        acfWindow = Int(odfRate * 6)
        estimateEvery = max(1, Int(odfRate * 0.25))
    }

    deinit {
        vDSP_destroy_fftsetup(fft)
        for p in [ring, lin, window, re, im, mag, prevLog, odf, odfLin, acf] { p.deallocate() }
    }

    func reset() {
        ring.update(repeating: 0, count: n); prevLog.update(repeating: 0, count: n / 2); odf.update(repeating: 0, count: cap)
        ringPos = 0; pending = 0; total = 0; odfHead = 0; frames = 0; lastFrameTime = 0
        low1 = 0; low2 = 0; lowMean = 0; lowVar = 0; lowPeak = 0
        hitCount = 0; hitStrength = 0; hitTime = -1e9
        eSmooth = 0; bSmooth = 0; ePeak = 0; bPeak = 0; silentFrames = 0
        bpm = 0; conf = 0; cand = 0; candRuns = 0; anchor = 0; haveAnchor = false; sinceEstimate = 0
        latest = BeatState()
    }

    /// Feed mono samples. `endTime` is the time of the end of this chunk (any clock; the state uses the same clock).
    /// Cheap and allocation free. Call from one thread at a time.
    func process(_ p: UnsafePointer<Float>, count: Int, endTime: Double) {
        guard count > 0 else { return }
        let finalTotal = total + count
        var i = 0
        while i < count {
            let take = min(count - i, hop - pending)
            for j in 0..<take {
                ring[ringPos] = p[i + j]
                ringPos += 1; if ringPos == n { ringPos = 0 }
            }
            i += take; pending += take
            if pending == hop {
                pending = 0
                let consumed = total + i
                // time of the window centre
                let centre = consumed - n / 2
                let t = endTime - Double(finalTotal - centre) / sampleRate - onsetDelay
                frame(at: t)
            }
        }
        total = finalTotal
        latest = makeState(now: endTime)
    }

    func process(_ samples: [Float], endTime: Double) {
        samples.withUnsafeBufferPointer { if let b = $0.baseAddress { process(b, count: $0.count, endTime: endTime) } }
    }

    // MARK: per frame

    private func frame(at t: Double) {
        // linearise: oldest sample sits at ringPos
        let first = n - ringPos
        lin.update(from: ring + ringPos, count: first)
        (lin + first).update(from: ring, count: ringPos)
        var rms: Float = 0
        vDSP_rmsqv(lin + n - hop, 1, &rms, vDSP_Length(hop))
        vDSP_vmul(lin, 1, window, 1, lin, 1, vDSP_Length(n))
        var split = DSPSplitComplex(realp: re, imagp: im)
        UnsafeRawPointer(lin).withMemoryRebound(to: DSPComplex.self, capacity: n / 2) {
            vDSP_ctoz($0, 2, &split, 1, vDSP_Length(n / 2))
        }
        vDSP_fft_zrip(fft, &split, 1, log2n, FFTDirection(kFFTDirection_Forward))
        vDSP_zvabs(&split, 1, mag, 1, vDSP_Length(n / 2))

        let silent = rms < 1e-3
        silentFrames = silent ? silentFrames + 1 : 0
        // magnitudes scale with n; 1/n keeps amplitude ~ magnitude
        let norm: Float = 1.0 / Float(n)
        var lowFlux: Float = 0, hiFlux: Float = 0
        var bassSq: Float = 0
        for k in 1...kHi1 {
            let m = mag[k] * norm
            let l = logf(1 + 400 * m)
            let d = l - prevLog[k]
            prevLog[k] = l
            if d > 0 {
                if k >= kLow0 && k < kLow1 { lowFlux += d } else if k >= kLow1 { hiFlux += d }
            }
            if k >= kLow0 && k < kLow1 { bassSq += m * m }
        }
        let nLow = Float(kLow1 - kLow0), nHi = Float(max(1, kHi1 - kLow1))
        let lowV = silent ? 0 : lowFlux / nLow
        let v = silent ? 0 : lowV + 0.2 * hiFlux / nHi * 4
        odf[odfHead] = v
        odfHead += 1; if odfHead == cap { odfHead = 0 }
        frames += 1
        lastFrameTime = t

        updateHits(lowV, frameTime: t)
        updateLevels(rms: Double(rms), bass: Double(bassSq.squareRoot()))

        sinceEstimate += 1
        if sinceEstimate >= estimateEvery {
            sinceEstimate = 0
            estimate()
        }
    }

    private func updateHits(_ v: Float, frameTime t: Double) {
        let dt = Float(1 / odfRate)
        let a = 1 - expf(-dt / 1.5)
        lowMean += a * (v - lowMean)
        let d = v - lowMean
        lowVar += a * (d * d - lowVar)
        lowPeak = max(v, lowPeak * expf(-dt * 0.693 / 6))
        let thr = lowMean + 2.0 * lowVar.squareRoot()
        // low1 was the previous frame: a peak if it beats both neighbours
        if low1 > low2 && low1 >= v && low1 > thr && low1 > 0.2 * lowPeak && low1 > 0.01 {
            let ht = t - 1 / odfRate
            if ht - hitTime > 0.2 {
                hitCount += 1
                hitTime = ht
                hitStrength = Double(min(1, low1 / max(lowPeak, 1e-6)))
            }
        }
        low2 = low1; low1 = v
    }

    private func updateLevels(rms: Double, bass: Double) {
        let dt = 1 / odfRate
        func follow(_ s: inout Double, _ x: Double) {
            let tc = x > s ? 0.04 : 0.35
            s += (1 - exp(-dt / tc)) * (x - s)
        }
        follow(&eSmooth, rms); follow(&bSmooth, bass)
        let decay = exp(-dt * 0.693 / 12)
        ePeak = max(eSmooth, ePeak * decay); bPeak = max(bSmooth, bPeak * decay)
    }

    // MARK: tempo and phase (every ~0.25 s)

    private func estimate() {
        let nFrames = min(frames, acfWindow)
        guard nFrames >= Int(odfRate * 2.5) else { return }
        // linearise the newest nFrames of ODF (oldest first), remove the mean
        var start = odfHead - nFrames
        if start < 0 { start += cap }
        let firstPart = min(nFrames, cap - start)
        odfLin.update(from: odf + start, count: firstPart)
        if firstPart < nFrames { (odfLin + firstPart).update(from: odf, count: nFrames - firstPart) }
        var mean: Float = 0
        vDSP_meanv(odfLin, 1, &mean, vDSP_Length(nFrames))
        var negMean = -mean
        vDSP_vsadd(odfLin, 1, &negMean, odfLin, 1, vDSP_Length(nFrames))
        var zero: Float = 0
        vDSP_dotpr(odfLin, 1, odfLin, 1, &zero, vDSP_Length(nFrames))
        let var0 = zero / Float(nFrames)
        guard var0 > 1e-8, silentFrames < Int(odfRate * 0.5), eSmooth > 0.02 * ePeak else {
            conf *= 0.5
            if conf < 0.02 { conf = 0 }
            publishGrid(newMeasure: nil)
            return
        }
        let maxLag = min(2 * lagMax + 2, nFrames - Int(odfRate * 1.0))
        var l = lagMin - 1
        while l <= maxLag {
            var d: Float = 0
            vDSP_dotpr(odfLin, 1, odfLin + l, 1, &d, vDSP_Length(nFrames - l))
            acf[l] = d / Float(nFrames - l) / var0
            l += 1
        }
        // score and pick
        var bestScore: Float = -1, bestLag = 0
        for lag in lagMin...lagMax where 2 * lag + 2 <= maxLag {
            let tempo = 60 * odfRate / Double(lag)
            if tempo < 58 || tempo > 182 { continue }
            let s = score(lag)
            if !(acf[lag] >= acf[lag - 1] && acf[lag] >= acf[lag + 1]) { continue }   // local peak of a(t)
            let o = log2(tempo / 130) / 0.75
            let prior = Float(exp(-0.5 * o * o))
            let ws = s * prior
            if ws > bestScore { bestScore = ws; bestLag = lag }
        }
        guard bestLag > 0 else { conf *= 0.7; publishGrid(newMeasure: nil); return }
        // parabolic refinement of the combined score
        let y0 = score(bestLag - 1), y1 = score(bestLag), y2 = score(bestLag + 1)
        let den = y0 - 2 * y1 + y2
        var delta = 0.0
        if den < -1e-9 { delta = Double(0.5 * (y0 - y2) / den); delta = max(-1, min(1, delta)) }
        let tempo = 60 * odfRate / (Double(bestLag) + delta)
        let a1 = Double(acf[bestLag])
        let raw = max(0, min(1, (a1 - 0.08) / 0.4))
        // confidence follows quickly down, slowly up
        conf += (raw > conf ? 0.5 : 0.5) * (raw - conf)

        // tempo tracking with hysteresis: small differences are followed, big jumps need 3 agreeing estimates
        if bpm == 0 {
            bpm = tempo; cand = 0; candRuns = 0
        } else if abs(tempo / bpm - 1) < 0.06 {
            bpm += 0.35 * (tempo - bpm); cand = 0; candRuns = 0
        } else {
            if cand > 0 && abs(tempo / cand - 1) < 0.05 { candRuns += 1; cand = tempo } else { cand = tempo; candRuns = 1 }
            if candRuns >= 3 { bpm = cand; cand = 0; candRuns = 0; haveAnchor = haveAnchor && conf > 0.5 }
        }
        // phase: comb over the newest beats
        let P = odfRate * 60 / bpm
        var bestPhi = 0, best: Float = -.infinity
        let nPhi = Int(P.rounded(.up))
        for phi in 0..<nPhi {
            let s = comb(phi: Double(phi), period: P, n: nFrames)
            if s > best { best = s; bestPhi = phi }
        }
        let c0 = comb(phi: Double(bestPhi - 1), period: P, n: nFrames)
        let c2 = comb(phi: Double(bestPhi + 1), period: P, n: nFrames)
        let dn = c0 - 2 * best + c2
        var dphi = 0.0
        if dn < -1e-9 { dphi = max(-1, min(1, Double(0.5 * (c0 - c2) / dn))) }
        let measured = lastFrameTime - (Double(bestPhi) + dphi) / odfRate
        publishGrid(newMeasure: measured)
    }

    private func score(_ lag: Int) -> Float { acf[lag] + 0.5 * acf[2 * lag] }

    /// Weighted sum of the ODF at phi, phi+P, phi+2P ... frames before the newest frame.
    private func comb(phi: Double, period: Double, n nFrames: Int) -> Float {
        var s: Float = 0
        var w: Float = 1
        var k = 0
        while k < 8 {
            let pos = Double(nFrames - 1) - phi - Double(k) * period
            if pos < 1 { break }
            let i0 = Int(pos)
            let f = Float(pos - Double(i0))
            s += w * (odfLin[i0] * (1 - f) + odfLin[min(i0 + 1, nFrames - 1)] * f)
            w *= 0.85
            k += 1
        }
        return s
    }

    private func publishGrid(newMeasure: Double?) {
        guard bpm > 0 else { return }
        let period = 60 / bpm
        if let m = newMeasure {
            if !haveAnchor || conf < 0.15 {
                anchor = m; haveAnchor = true
            } else {
                let g = anchor + ((m - anchor) / period).rounded() * period
                let err = m - g
                anchor = g + (conf > 0.4 ? 0.3 : 0.1) * err
            }
        }
    }

    private func makeState(now: Double) -> BeatState {
        var s = BeatState()
        s.bpm = bpm
        s.confidence = conf
        s.stamp = now
        if haveAnchor, bpm > 0 {
            let period = 60 / bpm
            let k = ((now - anchor) / period).rounded(.down)
            s.lastBeatTime = anchor + k * period
        }
        let floorRMS = 0.02
        s.energy = silentFrames > 8 ? 0 : max(0, min(1, eSmooth / max(ePeak, floorRMS)))
        s.bass = silentFrames > 8 ? 0 : max(0, min(1, bSmooth / max(bPeak, floorRMS * 0.5)))
        s.hitCount = hitCount; s.hitStrength = hitStrength; s.hitTime = hitTime
        return s
    }
}
