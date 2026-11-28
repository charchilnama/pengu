import CoreGraphics
import Foundation

// Maps the app's existing events onto sound cues (pure; needs only PetTypes.swift). Tests: Tests/test-sounds.sh.
enum SoundEvents {
    static func cue(for event: PetEvent) -> SoundCue? {
        switch event {
        case .poke: return .poke
        case .thrown(let v): return .thrown(speed: Double(hypot(v.dx, v.dy)))
        case .bounced(let speed, _): return .bounced(speed: Double(speed))
        case .wallSplat: return .wallHit
        case .ceilingBonk: return .ceilingHit
        case .landed(let speed): return .landed(speed: Double(speed))
        case .agent(let mood):
            switch mood {
            case .needsYou: return .agentNeedsYou
            case .finished: return .agentFinished
            case .error: return .agentError
            default: return nil
            }
        case .react(let name):
            // drag./throw./fall. previews have their own sounds from the events they replay.
            return .clip(name)
        default: return nil
        }
    }
}
