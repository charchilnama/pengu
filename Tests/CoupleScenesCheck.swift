import Foundation

/// Checks the shipped couple scenes against the shipped clips: every `.play(base:)` must resolve for both him and her
/// (symmetric "<base>" or "<base>-him" + "<base>-her") and every resolved clip needs its "-l" mirrored twin.
@main struct CoupleScenesCheck {
    static func main() {
        let exists: (String) -> Bool = { ReactionCatalog.named($0) != nil }
        let scenes = CoupleEpisodes.all
        print("scenes: \(scenes.count), clips registered: \(CoupleClips.all.count)")
        var problems: [String] = []
        var seen = Set<String>()
        for e in scenes {
            if !seen.insert(e.id).inserted { problems.append("\(e.id): duplicate scene id") }
            if e.steps.isEmpty { problems.append("\(e.id): no steps") }
            for g in CoupleLogic.clipGaps(e.steps, exists: exists) { problems.append("\(e.id) (\(e.title)): \(g)") }
        }
        // the fixed greeting / goodbye / cuddle clips used by the director
        for base in [CoupleLogic.meetClip, CoupleLogic.nuzzleClip, CoupleLogic.holdClip, CoupleLogic.waveClip] {
            for g in CoupleLogic.clipGaps([.play(base: base, seconds: 1)], exists: exists) { problems.append("built-in: \(g)") }
        }
        if problems.isEmpty { print("PASS couple scenes: every clip resolves and has its mirrored twin"); return }
        print("GAPS (\(problems.count)):")
        problems.forEach { print("  - \($0)") }
        print("FAILED couple scenes")
        exit(1)
    }
}
