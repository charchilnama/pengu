import Foundation

/// Scenes H1-H13 (his mishaps), S2, S4-S16 (tricks and games). See docs/COUPLE_SCENES.md.
/// Clip durations live in Brain/Reactions/CoupleClipsMishaps*.swift (the `seconds` below match them).
enum CoupleEpisodesMishaps {
    private static func ep(_ id: String, _ title: String, _ kind: CoupleSceneKind, _ steps: [CoupleStepKind],
                           weight: Double = 1, anger: ClosedRange<Double> = 0...0.6) -> CoupleEpisode {
        CoupleEpisode(id: id, title: title, kind: kind, steps: steps, weight: weight, angerRange: anger)
    }

    static let all: [CoupleEpisode] = [
        // ---- his mishaps (she laughs, sighs, rolls her eyes; sweet endings lower her anger)
        ep("H1", "Showing off backfires", .fun, [.play(base: "show-flip", seconds: 5.0), .wait(seconds: 0.5), .anger(delta: 0.03)]),
        ep("H2", "Flower and the bee", .fun, [.play(base: "bee-chase", seconds: 5.2), .anger(delta: 0.05)]),
        ep("H3", "Fish too heavy", .fun, [.play(base: "fish-heavy", seconds: 5.6), .anger(delta: -0.08)]),
        ep("H4", "Wrong gift", .fun, [.play(base: "rock-gift", seconds: 5.0), .anger(delta: -0.08)]),
        ep("H5", "Burnt cooking", .fun, [.play(base: "burnt-cooking", seconds: 5.6), .anger(delta: 0.05)]),
        ep("H6", "Forgot the date", .tease, [.play(base: "late-date", seconds: 6.0), .anger(delta: 0.12)], anger: 0...0.5),
        ep("H7", "Sleepwalking", .tease, [.play(base: "sleepwalk", seconds: 5.0), .anger(delta: 0.1)]),
        ep("H8", "Flower rocket", .fun, [.play(base: "flower-rocket", seconds: 5.8), .anger(delta: -0.1)]),
        ep("H9", "Wrong-foot dance", .fun, [.play(base: "wrong-foot", seconds: 5.4), .anger(delta: 0.05)]),
        ep("H10", "Trap fail", .fun, [.play(base: "trap-fail", seconds: 5.4), .anger(delta: -0.05)]),
        ep("H11", "Too many flowers", .fun, [.play(base: "flower-wall", seconds: 5.6), .anger(delta: -0.05)]),
        ep("H12", "Lost in thought", .fun, [.play(base: "butterfly", seconds: 6.0), .anger(delta: 0.03)]),
        ep("H13", "Sneeze back", .tease, [.play(base: "sneeze-flower", seconds: 5.0), .anger(delta: 0.15)]),

        // ---- tricks and games
        ep("S2", "Hide her bow", .tease, [.play(base: "hide-bow", seconds: 5.4), .anger(delta: 0.15), .follow(leader: .her, seconds: 3), .regroup]),
        ep("S4", "Mirror game", .tease, [.play(base: "mirror", seconds: 6.0), .anger(delta: 0.06)]),
        ep("S5", "Sneak scare", .tease, [.play(base: "sneak-scare", seconds: 4.6), .anger(delta: 0.12), .chase(chaser: .her, seconds: 3), .regroup]),
        ep("S6", "Fake flower", .fun, [.play(base: "fake-flower", seconds: 5.0), .anger(delta: -0.05)]),
        ep("S7", "Belly bump", .tease, [.play(base: "belly-bump", seconds: 5.2), .anger(delta: 0.05), .regroup]),
        ep("S8", "Cold flipper", .tease, [.play(base: "cold-flipper", seconds: 5.2), .anger(delta: 0.15)]),
        ep("S9", "Tag", .fun, [.play(base: "tag", seconds: 3.0), .chase(chaser: .her, seconds: 4.0),
                               .play(base: "tag-caught", seconds: 3.0), .anger(delta: -0.05), .regroup]),
        ep("S10", "Snowball fight", .fun, [.play(base: "snowball", seconds: 6.0), .anger(delta: -0.08)]),
        ep("S11", "Rock paper scissors", .tease, [.play(base: "rps", seconds: 6.0), .anger(delta: 0.15)]),
        ep("S12", "Staring contest", .fun, [.play(base: "staring", seconds: 6.0), .anger(delta: -0.06)]),
        ep("S13", "Hide and seek", .fun, [.play(base: "hide-seek", seconds: 6.4), .anger(delta: -0.03), .regroup]),
        ep("S14", "Tickle attack", .fun, [.play(base: "tickle", seconds: 6.0), .anger(delta: -0.03)]),
        ep("S15", "Whoopee cushion", .tease, [.play(base: "whoopee", seconds: 5.4), .anger(delta: 0.2), .chase(chaser: .her, seconds: 3), .regroup]),
        ep("S16", "Paper plane", .fun, [.play(base: "paper-plane", seconds: 6.0), .anger(delta: 0.03)]),
    ]
}
