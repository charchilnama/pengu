import CoreAudio
import Foundation
import os

/// System-output capture without screen recording and without the microphone: a Core Audio process tap (macOS 14.2+)
/// wrapped in a private aggregate device with an IO block. The IO block downmixes to mono, runs `BeatAnalyzer` (about
/// 20 us per buffer, no allocation) and publishes the result to `BeatSignal.shared`. Audio is analysed in place; it is
/// never stored, written to disk or sent anywhere. The orange "audio capture" indicator is on only while a tap exists,
/// and `BeatListener` creates one only while "Dance to music" and "Dance to the beat" are on AND music is playing.
final class BeatTap: @unchecked Sendable {
    enum Failure: Error, Equatable { case unavailable, permission, status(OSStatus), format }

    private var tapID = AudioObjectID(kAudioObjectUnknown)
    private var aggID = AudioObjectID(kAudioObjectUnknown)
    private var procID: AudioDeviceIOProcID?
    private let queue = DispatchQueue(label: "com.charchil.pengu.beat-tap", qos: .userInteractive)
    private var analyzer: BeatAnalyzer?
    private let capacity = 8192
    private let mono: UnsafeMutablePointer<Float>
    private let stats = OSAllocatedUnfairLock(initialState: Stats())
    private(set) var outputUID: String?

    struct Stats: Sendable { var started = 0.0; var lastHeard = 0.0; var buffers = 0 }
    private static let timebase: (numer: Double, denom: Double) = {
        var tb = mach_timebase_info_data_t(); mach_timebase_info(&tb); return (Double(tb.numer), Double(tb.denom))
    }()

    init() { mono = .allocate(capacity: 8192); mono.initialize(repeating: 0, count: 8192) }
    deinit { stop(); mono.deallocate() }

    var isRunning: Bool { procID != nil }
    /// Seconds since a buffer with audible sound last arrived (large if never), and since the tap started.
    func heardSilenceFor(now: Double) -> (sinceSound: Double, sinceStart: Double) {
        let s = stats.withLock { $0 }
        return (s.lastHeard > 0 ? now - s.lastHeard : .infinity, now - s.started)
    }

    static func defaultOutputDevice() -> AudioObjectID? {
        var dev = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDefaultOutputDevice,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &dev) == noErr, dev != 0 else { return nil }
        return dev
    }

    static func uid(of dev: AudioObjectID) -> String? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyDeviceUID,
                                              mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cf: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(dev, &addr, 0, nil, &size, &cf) == noErr, let c = cf else { return nil }
        return c.takeRetainedValue() as String
    }

    func start() throws {
        guard procID == nil else { return }
        guard #available(macOS 14.2, *) else { throw Failure.unavailable }
        guard let dev = Self.defaultOutputDevice(), let uid = Self.uid(of: dev) else { throw Failure.unavailable }
        outputUID = uid
        do { try startTap(outputUID: uid) } catch { stop(); throw error }
    }

    @available(macOS 14.2, *)
    private func startTap(outputUID: String) throws {
        // Mono mixdown of everything that plays on the system (no process excluded). Not muted: the user still hears it.
        let desc = CATapDescription(monoGlobalTapButExcludeProcesses: [])
        desc.name = "Pengu beat tap"
        desc.uuid = UUID()
        desc.isPrivate = true
        desc.muteBehavior = .unmuted
        var st = AudioHardwareCreateProcessTap(desc, &tapID)
        guard st == noErr else { throw st == kAudioHardwareIllegalOperationError ? Failure.permission : Failure.status(st) }

        // tap format (Float32 expected)
        var fmt = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        var addr = AudioObjectPropertyAddress(mSelector: kAudioTapPropertyFormat, mScope: kAudioObjectPropertyScopeGlobal,
                                              mElement: kAudioObjectPropertyElementMain)
        st = AudioObjectGetPropertyData(tapID, &addr, 0, nil, &size, &fmt)
        guard st == noErr else { throw Failure.status(st) }
        guard fmt.mFormatID == kAudioFormatLinearPCM, fmt.mBitsPerChannel == 32, fmt.mFormatFlags & kAudioFormatFlagIsFloat != 0,
              fmt.mSampleRate >= 8000 else { throw Failure.format }
        let channels = max(1, Int(fmt.mChannelsPerFrame))
        let nonInterleaved = fmt.mFormatFlags & kAudioFormatFlagIsNonInterleaved != 0
        let an = BeatAnalyzer(sampleRate: fmt.mSampleRate)
        analyzer = an

        let agg: [String: Any] = [
            kAudioAggregateDeviceNameKey: "Pengu beat tap",
            kAudioAggregateDeviceUIDKey: UUID().uuidString,
            kAudioAggregateDeviceMainSubDeviceKey: outputUID,
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceTapAutoStartKey: true,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: outputUID]],
            kAudioAggregateDeviceTapListKey: [[kAudioSubTapDriftCompensationKey: true, kAudioSubTapUIDKey: desc.uuid.uuidString]],
        ]
        st = AudioHardwareCreateAggregateDevice(agg as CFDictionary, &aggID)
        guard st == noErr else { throw Failure.status(st) }

        let mono = self.mono, cap = capacity, tb = Self.timebase, stats = self.stats, sr = fmt.mSampleRate
        stats.withLock { $0 = Stats(started: ProcessInfo.processInfo.systemUptime, lastHeard: 0, buffers: 0) }
        st = AudioDeviceCreateIOProcIDWithBlock(&procID, aggID, queue) { _, inData, inTime, _, _ in
            // Audio IO thread: no allocation, no I/O. Downmix -> analyze -> publish.
            let list = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inData))
            guard list.count > 0 else { return }
            var frames = 0
            if nonInterleaved && list.count > 1 {
                frames = min(cap, Int(list[0].mDataByteSize) / 4)
                for f in 0..<frames { mono[f] = 0 }
                var used = 0
                for b in list {
                    guard let d = b.mData?.assumingMemoryBound(to: Float.self) else { continue }
                    let n = min(frames, Int(b.mDataByteSize) / 4)
                    for f in 0..<n { mono[f] += d[f] }
                    used += 1
                }
                let k = 1 / Float(max(1, used))
                for f in 0..<frames { mono[f] *= k }
            } else {
                guard let d = list[0].mData?.assumingMemoryBound(to: Float.self) else { return }
                let ch = nonInterleaved ? 1 : channels
                frames = min(cap, Int(list[0].mDataByteSize) / (4 * ch))
                if ch == 1 { for f in 0..<frames { mono[f] = d[f] } }
                else {
                    let k = 1 / Float(ch)
                    for f in 0..<frames { var s: Float = 0; for c in 0..<ch { s += d[f * ch + c] }; mono[f] = s * k }
                }
            }
            guard frames > 0 else { return }
            var peak: Float = 0
            for f in 0..<frames { peak = max(peak, abs(mono[f])) }
            let valid = inTime.pointee.mFlags.contains(.hostTimeValid)
            let startSec = valid ? Double(inTime.pointee.mHostTime) * tb.numer / tb.denom / 1e9 : ProcessInfo.processInfo.systemUptime - Double(frames) / sr
            let end = startSec + Double(frames) / sr
            an.process(mono, count: frames, endTime: end)
            BeatSignal.shared.publish(an.state)
            let now = ProcessInfo.processInfo.systemUptime
            let audible = peak > 1e-5
            stats.withLock { $0.buffers += 1; if audible { $0.lastHeard = now } }
        }
        guard st == noErr else { throw Failure.status(st) }
        st = AudioDeviceStart(aggID, procID)
        guard st == noErr else { throw Failure.status(st) }
    }

    func stop() {
        if let p = procID {
            if aggID != kAudioObjectUnknown { AudioDeviceStop(aggID, p) }
            if aggID != kAudioObjectUnknown { AudioDeviceDestroyIOProcID(aggID, p) }
            procID = nil
        }
        if aggID != kAudioObjectUnknown { AudioHardwareDestroyAggregateDevice(aggID); aggID = AudioObjectID(kAudioObjectUnknown) }
        if tapID != kAudioObjectUnknown {
            if #available(macOS 14.2, *) { AudioHardwareDestroyProcessTap(tapID) }
            tapID = AudioObjectID(kAudioObjectUnknown)
        }
        analyzer = nil
        BeatSignal.shared.clear()
    }
}
