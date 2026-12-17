import Foundation

/// Scenes C2-C9, A1-A10 (story chain, her accidents), S1, S3. See docs/COUPLE_SCENES.md.
/// Clips live in Brain/Reactions/CoupleClipsStory*.swift (base names below; "-him" / "-her" variants are played per pet).
enum CoupleEpisodesStory {
    static let all: [CoupleEpisode] = tease + makeUp + hammer + slips + accidents + tricks

    // MARK: C2, C4: teasing and attitude
    private static let tease: [CoupleEpisode] = [
        // C2: he pokes, she puffs up, stomps off; he follows later (C3)
        CoupleEpisode(id: "C2", title: "Tease then anger", kind: .tease, steps: [
            .play(base: "couple-tease", seconds: 3.8), .anger(delta: 0.55),
            .leaveAlone(who: .her, distance: 260), .wait(seconds: 1.0), .regroup,
        ], weight: 1.4, angerRange: 0...0.7),
        // C4: he does sit-ups showing off, she stands with attitude
        CoupleEpisode(id: "C4", title: "Sit-ups and attitude", kind: .tease, steps: [
            .play(base: "couple-situps", seconds: 6.2), .anger(delta: 0.25),
        ], weight: 1.0, angerRange: 0...0.7),
    ]

    // MARK: C3: follow and make up
    private static let makeUp: [CoupleEpisode] = [
        // C3: she stalks off, he trails her, first flower refused, second try works
        CoupleEpisode(id: "C3", title: "Follow and make up", kind: .makeUp, steps: [
            .leaveAlone(who: .her, distance: 200),
            .follow(leader: .her, seconds: 5),
            .play(base: "couple-offer-fail", seconds: 4.0),
            .follow(leader: .her, seconds: 3.5),
            .play(base: "couple-offer", seconds: 5.4),
            .regroup, .anger(delta: -1),
        ], weight: 1.5, angerRange: 0.2...1),
        // C3b: shorter, she forgives at the first flower
        CoupleEpisode(id: "C3b", title: "Make up with a flower", kind: .makeUp, steps: [
            .follow(leader: .her, seconds: 4),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -1),
        ], weight: 1.0, angerRange: 0.2...1),
    ]

    // MARK: C5, C6: hammer scenes (she fetches the hammer, he runs, then he makes up with a flower)
    private static let hammer: [CoupleEpisode] = [
        CoupleEpisode(id: "C5", title: "Hammer chase", kind: .fight, steps: [
            .play(base: "couple-hammer-start", seconds: 2.4),
            .chase(chaser: .her, seconds: 3.5),
            .play(base: "couple-hammer-smash", seconds: 5.0),
            .wait(seconds: 0.5),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -1),
        ], weight: 1.4, angerRange: 0.5...1, usesHammer: true),
        // C6a: he dodges, the hammer sticks in the floor
        CoupleEpisode(id: "C6a", title: "Dodge, hammer stuck in the floor", kind: .fight, steps: [
            .play(base: "couple-hammer-start", seconds: 2.4),
            .chase(chaser: .her, seconds: 3.0),
            .play(base: "couple-hammer-stuck", seconds: 5.4),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -0.8),
        ], weight: 1.0, angerRange: 0.5...1, usesHammer: true),
        // C6b: she misses twice and gets angrier
        CoupleEpisode(id: "C6b", title: "She misses twice", kind: .fight, steps: [
            .play(base: "couple-hammer-start", seconds: 2.4),
            .chase(chaser: .her, seconds: 3.0),
            .play(base: "couple-hammer-miss", seconds: 6.0),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -0.7),
        ], weight: 1.0, angerRange: 0.5...1, usesHammer: true),
        // C6c: he pulls out a shield, the hammer bounces back
        CoupleEpisode(id: "C6c", title: "Shield", kind: .fight, steps: [
            .play(base: "couple-hammer-start", seconds: 2.4),
            .chase(chaser: .her, seconds: 2.5),
            .play(base: "couple-hammer-shield", seconds: 4.8),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -0.8),
        ], weight: 0.9, angerRange: 0.5...1, usesHammer: true),
        // C6d: frying pan instead of the hammer
        CoupleEpisode(id: "C6d", title: "Frying pan", kind: .fight, steps: [
            .chase(chaser: .her, seconds: 3.0),
            .play(base: "couple-pan", seconds: 4.4),
            .wait(seconds: 0.4),
            .play(base: "couple-offer", seconds: 5.4),
            .anger(delta: -0.8),
        ], weight: 0.9, angerRange: 0.5...1, usesHammer: true),
    ]

    // MARK: C7-C9: banana peel
    private static let slips: [CoupleEpisode] = [
        // C7: she slips, he laughs, she gets up angry
        CoupleEpisode(id: "C7", title: "Slip and tease", kind: .tease, steps: [
            .play(base: "couple-slip", seconds: 5.8), .anger(delta: 0.5),
        ], weight: 1.2, angerRange: 0...0.6),
        // C8: he helps her up, her anger drops
        CoupleEpisode(id: "C8", title: "Slip, helped up", kind: .fun, steps: [
            .play(base: "couple-slip-help", seconds: 5.8), .anger(delta: -0.3),
        ], weight: 1.0, angerRange: 0...0.8),
        // C9: he slips, she laughs
        CoupleEpisode(id: "C9", title: "He slips, she laughs", kind: .fun, steps: [
            .play(base: "couple-slipped", seconds: 5.8),
        ], weight: 1.0, angerRange: 0...0.7),
    ]

    // MARK: A1-A10: she has an accident, he teases
    private static let accidents: [CoupleEpisode] = [
        CoupleEpisode(id: "A1", title: "Ice-cream drop", kind: .tease, steps: [
            .play(base: "couple-icecream", seconds: 6.4), .anger(delta: 0.1),
        ], weight: 1.0, angerRange: 0...0.6),
        // A2: he photographs her feet in the snow, she pops out furious, he digs a flower out and she forgives
        CoupleEpisode(id: "A2", title: "Stuck in the snow", kind: .tease, steps: [
            .play(base: "couple-snow", seconds: 7.0), .anger(delta: 0.6),
            .play(base: "couple-offer", seconds: 5.4), .anger(delta: -0.6),
        ], weight: 1.0, angerRange: 0...0.5),
        CoupleEpisode(id: "A3", title: "Dizzy spin", kind: .tease, steps: [
            .play(base: "couple-spin", seconds: 6.4), .anger(delta: 0.5),
            .chase(chaser: .her, seconds: 3.0), .regroup,
        ], weight: 1.0, angerRange: 0...0.6),
        CoupleEpisode(id: "A4", title: "Hiccups", kind: .tease, steps: [
            .play(base: "couple-hiccup", seconds: 6.2), .anger(delta: 0.15),
        ], weight: 1.0, angerRange: 0...0.7),
        CoupleEpisode(id: "A5", title: "Sneeze, bow flies off", kind: .tease, steps: [
            .play(base: "couple-sneeze", seconds: 6.0), .anger(delta: 0.3),
        ], weight: 1.0, angerRange: 0...0.6),
        CoupleEpisode(id: "A6", title: "Bow stuck", kind: .tease, steps: [
            .play(base: "couple-bowstuck", seconds: 6.0), .anger(delta: 0.1),
        ], weight: 0.9, angerRange: 0...0.7),
        CoupleEpisode(id: "A7", title: "Wet feet", kind: .tease, steps: [
            .play(base: "couple-wet", seconds: 6.2), .anger(delta: -0.1),
        ], weight: 0.9, angerRange: 0...0.7),
        CoupleEpisode(id: "A8", title: "Tripped by the scarf", kind: .tease, steps: [
            .play(base: "couple-scarf", seconds: 5.8), .anger(delta: 0.5),
            .chase(chaser: .her, seconds: 3.5), .regroup,
        ], weight: 1.0, angerRange: 0...0.6),
        CoupleEpisode(id: "A9", title: "Gets a fright", kind: .tease, steps: [
            .play(base: "couple-fright", seconds: 5.4), .anger(delta: 0.3),
        ], weight: 1.0, angerRange: 0...0.6),
        CoupleEpisode(id: "A10", title: "Bad hair day", kind: .tease, steps: [
            .play(base: "couple-hairday", seconds: 6.2), .anger(delta: 0.2),
        ], weight: 0.9, angerRange: 0...0.7),
    ]

    // MARK: S1, S3: stealing
    private static let tricks: [CoupleEpisode] = [
        CoupleEpisode(id: "S1", title: "Bow theft", kind: .tease, steps: [
            .play(base: "couple-bowtheft", seconds: 6.2), .anger(delta: 0.3),
        ], weight: 1.0, angerRange: 0...0.6),
        CoupleEpisode(id: "S3", title: "Fish stealing", kind: .tease, steps: [
            .play(base: "couple-fishsteal", seconds: 4.6), .anger(delta: 0.4),
            .chase(chaser: .her, seconds: 3.5),
            .play(base: "couple-fishback", seconds: 4.0), .anger(delta: -0.2),
        ], weight: 1.0, angerRange: 0...0.6),
    ]
}
