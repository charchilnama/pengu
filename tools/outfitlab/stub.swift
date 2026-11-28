// The brain calls SoundCenter (needs AVAudio + the app); the lab does not play sounds.
@MainActor final class SoundCenter {
    static let shared = SoundCenter()
    func observe(_ e: PetEvent) {}
    func walkFrame(stepPhase: Double, walking: Bool) {}
    func clipStarted(_ n: String) {}
}
