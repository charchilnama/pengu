import Foundation

// Renders SoundSynth (the app's own maths, 44.1 kHz mono) to 48 kHz 24-bit stereo WAV. Nothing is normalised:
// files are the synth output (peak 0.85) times an explicit gain listed below. Peaks are measured on the
// quantised 24-bit data and written to manifest.json.
//
// SoundSynth offers exactly one deterministic take per id (no seed/pitch parameters, and Sources/ must not change),
// so "-2"/"-3" takes are the SAME synth output replayed at another playback rate (pitch + duration change),
// resampled with a windowed sinc. They are derived, not something the app plays; manifest "derived" says so.

let outRate = 48_000.0
let inRate = SoundSynth.sampleRate

func sinc(_ x: Double) -> Double { abs(x) < 1e-9 ? 1 : sin(.pi * x) / (.pi * x) }

/// Read `src` at `step` input samples per output sample (step = rate * inRate/outRate), windowed sinc (Hann), 32 taps/side.
func resample(_ src: [Float], rate: Double) -> [Float] {
    let step = rate * inRate / outRate
    let cut = min(1.0, 1.0 / step)
    let half = 32
    let n = Int(Double(src.count) / step)
    var out = [Float](repeating: 0, count: n)
    for i in 0..<n {
        let c = Double(i) * step
        let lo = Int(c.rounded(.down)) - half + 1
        var acc = 0.0
        for k in lo...(lo + 2 * half - 1) where k >= 0 && k < src.count {
            let d = Double(k) - c
            let w = 0.5 * (1 + cos(.pi * d / Double(half)))
            acc += Double(src[k]) * cut * sinc(d * cut) * w
        }
        out[i] = Float(acc)
    }
    return out
}

func writeWAV(_ mono: [Float], to path: String) -> (peakDb: Double, peakAt: Double, dur: Double, maxAbs: Int32) {
    var q = [Int32](); q.reserveCapacity(mono.count)
    var maxAbs: Int32 = 0; var maxIdx = 0
    for (i, f) in mono.enumerated() {
        let v = Int32(max(-8_388_607, min(8_388_607, (Double(f) * 8_388_608).rounded())))
        q.append(v)
        if abs(v) > maxAbs { maxAbs = abs(v); maxIdx = i }
    }
    var d = Data()
    func u32(_ v: UInt32) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 4)) }
    func u16(_ v: UInt16) { var x = v.littleEndian; d.append(Data(bytes: &x, count: 2)) }
    let dataBytes = UInt32(q.count * 2 * 3)
    d.append("RIFF".data(using: .ascii)!); u32(36 + dataBytes); d.append("WAVEfmt ".data(using: .ascii)!)
    u32(16); u16(1); u16(2); u32(48_000); u32(48_000 * 6); u16(6); u16(24)
    d.append("data".data(using: .ascii)!); u32(dataBytes)
    for v in q { let u = UInt32(bitPattern: v); for _ in 0..<2 { d.append(UInt8(u & 0xFF)); d.append(UInt8((u >> 8) & 0xFF)); d.append(UInt8((u >> 16) & 0xFF)) } }
    try! d.write(to: URL(fileURLWithPath: path))
    let db = 20 * log10(Double(maxAbs) / 8_388_608)
    return (db, Double(maxIdx) / outRate, Double(q.count) / outRate, maxAbs)
}

struct Job { let file: String; let id: String; let base: SoundID; let rate: Double; let gain: Float; let note: String }
var jobs: [Job] = []
func add(_ file: String, _ base: SoundID, rate: Double = 1, gain: Float = 1, _ note: String) {
    jobs.append(Job(file: file, id: base.rawValue, base: base, rate: rate, gain: gain, note: note))
}
let takes: [(String, Double, String)] = [("-1", 1.0, "as the app plays it"), ("-2", 0.92, "derived: same synth at 0.92x rate (lower, longer)"), ("-3", 1.09, "derived: same synth at 1.09x rate (higher, shorter)")]
for id in [SoundID.chirp, .step, .pop] { for (s, r, n) in takes { add("\(id.rawValue)\(s)", id, rate: r, n) } }
add("chime", .chime, "as the app plays it")
add("attention", .attention, "as the app plays it")
add("blip", .blip, "as the app plays it")
// in-app gain for a throw is clamp01(0.45 + speed/2400): 300 px/s -> 0.575, 1000 -> 0.867, >=1320 -> 1.0 (fast)
add("whoosh-soft", .whoosh, gain: 0.575, "throw at 300 px/s (in-app gain 0.575)")
add("whoosh-medium", .whoosh, gain: 0.867, "throw at 1000 px/s (in-app gain 0.867)")
add("whoosh-fast", .whoosh, gain: 1.0, "throw at >=1320 px/s (in-app gain 1.0)")
add("whoosh-medium-2", .whoosh, rate: 0.92, gain: 0.867, "derived: medium whoosh at 0.92x rate")
add("whoosh-medium-3", .whoosh, rate: 1.09, gain: 0.867, "derived: medium whoosh at 1.09x rate")
// landing gain = clamp01(0.35 + speed/1200): 200 px/s -> 0.517; wall/ceiling hit = 1.0
add("thud-soft", .thud, gain: 0.517, "landing at 200 px/s (in-app gain 0.517)")
add("thud-hard", .thud, gain: 1.0, "wall splat / ceiling bonk (in-app gain 1.0)")

let outDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "video/assets/sound"
try! FileManager.default.createDirectory(atPath: outDir, withIntermediateDirectories: true)
var rows: [String] = []
print("file | id | dur s | peak dBFS | peak at s")
for j in jobs {
    let src = SoundSynth.samples(for: j.base)
    var s = resample(src, rate: j.rate)
    if j.gain != 1 { s = s.map { $0 * j.gain } }
    let r = writeWAV(s, to: "\(outDir)/\(j.file).wav")
    if r.maxAbs < 1000 || s.contains(where: { !$0.isFinite }) || r.maxAbs >= 8_388_607 { print("PROBLEM \(j.file)") }
    let pdb = (r.peakDb * 100).rounded() / 100, pat = (r.peakAt * 10000).rounded() / 10000, dur = (r.dur * 10000).rounded() / 10000
    print("\(j.file).wav | \(j.id) | \(dur) | \(pdb) | \(pat)")
    rows.append("  {\"file\": \"\(j.file).wav\", \"id\": \"\(j.id)\", \"durationSec\": \(dur), \"peakDb\": \(pdb), \"peakAtSec\": \(pat), \"note\": \"\(j.note)\"}")
}
try! ("[\n" + rows.joined(separator: ",\n") + "\n]\n").write(toFile: "\(outDir)/manifest.json", atomically: true, encoding: .utf8)
