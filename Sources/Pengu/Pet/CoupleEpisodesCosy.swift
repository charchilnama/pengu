import Foundation

/// Scenes W1-W16 (sweet and cozy) and E11-E22 (extras). See docs/COUPLE_SCENES.md.
/// Clip bases are defined in Brain/Reactions/CoupleClipsCosy*.swift ("<base>-him" / "<base>-her" or plain "<base>").
enum CoupleEpisodesCosy {
    private static func cosy(_ id: String, _ title: String, _ steps: [CoupleStepKind], kind: CoupleSceneKind = .cozy,
                             weight: Double = 1, anger: Double = -0.05) -> CoupleEpisode {
        var all = steps
        if anger != 0 { all.append(.anger(delta: anger)) }
        return CoupleEpisode(id: id, title: title, kind: kind, steps: all, weight: weight, angerRange: 0...0.3)
    }

    static let all: [CoupleEpisode] = [
        cosy("W1", "Sunset stand", [.play(base: "cosy-sunset", seconds: 7.0)], weight: 1.2),
        cosy("W2", "Dance, she leads", [.play(base: "cosy-dance", seconds: 8.0)], kind: .fun),
        cosy("W3", "Shared scarf", [.play(base: "cosy-scarf", seconds: 7.5)]),
        cosy("W4", "Heart in the snow", [.play(base: "cosy-heartsnow", seconds: 9.0)]),
        cosy("W5", "Piggyback", [.play(base: "cosy-piggyback", seconds: 7.0), .walkTogether(distance: 140), .wait(seconds: 0.5)], kind: .fun),
        cosy("W6", "Blanket tug", [.play(base: "cosy-blanket", seconds: 10.0)], kind: .fun),
        cosy("W7", "Hot cocoa", [.play(base: "cosy-cocoa", seconds: 10.0)]),
        cosy("W8", "One umbrella", [.play(base: "cosy-umbrella", seconds: 9.5)]),
        cosy("W9", "Stargazing", [.play(base: "cosy-stars", seconds: 11.0)]),
        cosy("W10", "Lullaby", [.play(base: "cosy-lullaby", seconds: 13.0)]),
        cosy("W11", "Picnic", [.play(base: "cosy-picnic", seconds: 11.0)]),
        cosy("W12", "Building a snowman", [.play(base: "cosy-snowman", seconds: 11.0)]),
        cosy("W13", "Sharing a fish", [.play(base: "cosy-fishshare", seconds: 9.0)]),
        cosy("W14", "Fireflies", [.play(base: "cosy-fireflies", seconds: 9.0)]),
        cosy("W15", "Hand-in-hand walk", [.play(base: "cosy-handwalk", seconds: 3.4), .walkTogether(distance: 260), .play(base: "cosy-handwalk", seconds: 3.4)]),
        cosy("W16", "Warm-up hug", [.play(base: "cosy-warmhug", seconds: 8.5)]),

        cosy("E11", "Mini quiz", [.play(base: "cosy-quiz", seconds: 11.0)], kind: .fun, anger: 0),
        cosy("E14", "Karaoke", [.play(base: "cosy-karaoke", seconds: 11.0)], kind: .fun, anger: 0),
        cosy("E15", "Shooting star wish", [.play(base: "cosy-wish", seconds: 9.5)]),
        cosy("E16", "Snow fort", [.play(base: "cosy-snowfort", seconds: 12.0)], kind: .fun, anger: 0),
        cosy("E17", "Tiny guitar", [.play(base: "cosy-guitar", seconds: 10.0)], kind: .fun, anger: 0),
        cosy("E18", "Coding together", [.play(base: "cosy-coding", seconds: 12.0)], kind: .fun, anger: 0),
        cosy("E19", "Nap leaning on each other", [.sit(seconds: 2.0), .play(base: "cosy-nap", seconds: 14.0)]),
        cosy("E20", "Peekaboo", [.play(base: "cosy-peekaboo", seconds: 8.5)], kind: .fun, anger: 0),
        cosy("E21", "Dance together (sync)", [.play(base: "cosy-syncdance", seconds: 9.0)], kind: .fun, anger: 0),
        cosy("E22", "Workout with stopwatch", [.play(base: "cosy-workout", seconds: 12.0)], kind: .fun, anger: 0),
    ]
}
