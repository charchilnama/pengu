import AVFoundation
import Foundation

// Lab: cold vs warm first-sound timing on the REAL output device, inaudible (main mixer volume 0, tap on the player node).
// Measures per trial: wall time of engine build+start, and time from the schedule call to the first non-silent sample
// reaching the node's output (render pipeline, excluding the physical device latency), plus how much of the sound's
// energy arrived in the tap window (clipping check). Build: tools/soundlab/build.sh
final class Box: @unchecked Sendable {
    let lock = NSLock(); var firstHost: UInt64 = 0; var energy = 0.0; var firstIdx = -1; var got: [Float] = []
}
func hostSec(_ h: UInt64) -> Double { AVAudioTime.seconds(forHostTime: h) }
let fmt = AVAudioFormat(standardFormatWithSampleRate: SoundSynth.sampleRate, channels: 1)!
func makeBuf(_ id: SoundID) -> AVAudioPCMBuffer {
    let s = SoundSynth.samples(for: id)
    let b = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(s.count))!
    b.frameLength = AVAudioFrameCount(s.count)
    s.withUnsafeBufferPointer { b.floatChannelData![0].update(from: $0.baseAddress!, count: s.count) }
    return b
}
func energyOf(_ b: AVAudioPCMBuffer) -> Double { (0..<Int(b.frameLength)).reduce(0.0) { $0 + Double(b.floatChannelData![0][$1]) * Double(b.floatChannelData![0][$1]) } }

func trial(warm: Bool, lead: Double, id: SoundID, playAt: Bool = false, settle: Double = 0.5) -> (startMs: Double, firstMs: Double, clipped: Double)? {
    let buf = makeBuf(id), total = energyOf(buf)
    let t0 = mach_absolute_time()
    let e = AVAudioEngine(); let n = AVAudioPlayerNode()
    e.attach(n); e.connect(n, to: e.mainMixerNode, format: fmt); e.mainMixerNode.outputVolume = 0
    let box = Box()
    n.installTap(onBus: 0, bufferSize: 512, format: fmt) { b, t in
        box.lock.lock(); defer { box.lock.unlock() }
        let p = b.floatChannelData![0]
        for i in 0..<Int(b.frameLength) {
            if box.firstIdx < 0 && abs(p[i]) > 1e-4 {
                box.firstIdx = i
                // render time of this sample (host clock), not when the tap callback ran
                box.firstHost = t.hostTime + AVAudioTime.hostTime(forSeconds: Double(i) / SoundSynth.sampleRate)
            }
            if box.firstIdx >= 0 { box.energy += Double(p[i]) * Double(p[i]); box.got.append(p[i]) }
        }
    }
    do { try e.start() } catch { print("engine start failed: \(error)"); return nil }
    let startMs = hostSec(mach_absolute_time() - t0) * 1000
    if warm {   // primed, left playing, idle a moment
        let sil = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 882)!; sil.frameLength = 882
        n.scheduleBuffer(sil, at: nil, options: [], completionHandler: nil); n.play()
        Thread.sleep(forTimeInterval: settle)
    }
    let call = mach_absolute_time()
    let when: AVAudioTime? = lead > 0 ? AVAudioTime(hostTime: call + AVAudioTime.hostTime(forSeconds: lead)) : nil
    if playAt && lead > 0 {
        n.scheduleBuffer(buf, at: nil, options: [], completionHandler: nil)
        n.play(at: when)
    } else {
        n.scheduleBuffer(buf, at: when, options: [], completionHandler: nil)
        if !n.isPlaying { n.play() }
    }
    Thread.sleep(forTimeInterval: Double(buf.frameLength) / SoundSynth.sampleRate + 0.6)
    box.lock.lock(); let fh = box.firstHost, en = box.energy; box.lock.unlock()
    n.removeTap(onBus: 0); e.stop()
    _ = en
    guard fh != 0 else { return (startMs, -1, -1) }
    // how many leading samples of the sound never reached the node output (find where the tap's first samples sit in the source)
    box.lock.lock(); let got = box.got; box.lock.unlock()
    let src = (0..<Int(buf.frameLength)).map { buf.floatChannelData![0][$0] }
    let s0 = src.firstIndex { abs($0) > 1e-4 } ?? 0
    var lost = -1.0
    for o in s0..<min(src.count - 64, s0 + 4000) where (0..<48).allSatisfy({ abs(got[$0] - src[o + $0]) < 1e-3 }) { lost = Double(o - s0); break }
    return (startMs, hostSec(Int64(bitPattern: fh) - Int64(bitPattern: call) > 0 ? fh - call : 0) * 1000, lost)
}

func report(_ name: String, warm: Bool, lead: Double, id: SoundID, playAt: Bool = false, settle: Double = 0.5) {
    var rows: [(Double, Double, Double)] = []
    for _ in 0..<5 { if let r = trial(warm: warm, lead: lead, id: id, playAt: playAt, settle: settle) { rows.append(r) }; Thread.sleep(forTimeInterval: 0.3) }
    guard !rows.isEmpty else { print("\(name): no data"); return }
    func f(_ k: KeyPath<(Double, Double, Double), Double>) -> String { rows.map { String(format: "%.0f", $0[keyPath: k]) }.joined(separator: " ") }
    print("\(name) [\(id)]: engine start ms: \(f(\.0)) | schedule->first sample ms: \(f(\.1)) | leading samples lost: \(f(\.2))")
}

for id in [SoundID.chime, .chirp] {
    report("COLD, no lead (old: start then schedule at once)", warm: false, lead: 0, id: id)
    report("COLD, scheduleBuffer(at: host+25ms) then play()", warm: false, lead: 0.025, id: id)
    report("COLD, scheduleBuffer(nil) then play(at: host+25ms)", warm: false, lead: 0.025, id: id, playAt: true)
    report("PRIMED just restarted (no settle), no lead", warm: true, lead: 0, id: id, settle: 0)
    report("PRIMED just restarted (no settle), scheduleBuffer(at: host+25ms)", warm: true, lead: 0.025, id: id, settle: 0)
    report("WARM primed + settled 0.5 s, no lead (steady state)", warm: true, lead: 0, id: id)
}
