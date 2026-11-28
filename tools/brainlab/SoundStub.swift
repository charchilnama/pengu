// Offscreen harness stand-in for Sound/SoundCenter.swift (the real one needs AVFoundation, PetController, MusicWatcher): no sound in contact sheets.
@MainActor final class SoundCenter {
    static let shared = SoundCenter()
    func observe(_ event: PetEvent) {}
    func clipStarted(_ name: String) {}
    func walkFrame(stepPhase: Double, walking: Bool) {}
}
