// Offscreen harness stand-in for Sound/SoundCenter.swift (the real one needs AVFoundation, PetController, MusicWatcher): no sound in contact sheets.
@MainActor final class SoundCenter {
    static let shared = SoundCenter()
    func observe(_ event: PetEvent, pitch: Double = 1) {}
    func clipStarted(_ name: String, pitch: Double = 1) {}
    func walkFrame(stepPhase: Double, walking: Bool) {}
}
