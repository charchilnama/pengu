import Foundation

/// Dudu-Bubu style couple scenes D1-D18 (approved previews, Dec 2026). Each is one `.playAt`: the director first walks the
/// pair to the gap the clip was authored for (design pt between the two window origins, = preview px / 2), then plays it.
/// Clip bases live in Brain/Reactions/CoupleClipsDudu{A,A2,B,C,D,D2,E}.swift. Plan: docs/COUPLE_DUDU_PLAN.md.
enum CoupleEpisodesDudu {
    private static func scene(_ id: String, _ title: String, _ base: String, _ seconds: Double, gap: CGFloat,
                              kind: CoupleSceneKind = .cozy, weight: Double = 1, anger: ClosedRange<Double> = 0...0.3,
                              hammer: Bool = false, relief: Double = -0.05) -> CoupleEpisode {
        var steps: [CoupleStepKind] = [.playAt(base: base, seconds: seconds, gap: gap)]
        if relief != 0 { steps.append(.anger(delta: relief)) }
        return CoupleEpisode(id: id, title: title, kind: kind, steps: steps, weight: weight, angerRange: anger, usesHammer: hammer)
    }

    static let all: [CoupleEpisode] = [
        scene("D1", "Cheek kiss", "dudu-cheek-kiss", 2.8, gap: 75),
        scene("D2", "Head bonk hug", "dudu-head-bonk-hug", 3.4, gap: 75, kind: .fun),
        scene("D3", "Big squeeze", "dudu-big-squeeze", 3.0, gap: 75),
        scene("D4", "Sorry hug", "dudu-sorry-hug", 3.5, gap: 75, kind: .makeUp, anger: 0.2...0.7, relief: -0.25),
        scene("D5", "Flower gift", "dudu-flower-gift", 3.3, gap: 120),
        scene("D6", "Share ice cream", "dudu-share-icecream", 3.3, gap: 72),
        scene("D7", "Feed fish", "dudu-feed-fish", 3.3, gap: 90),
        scene("D8", "Share scarf", "dudu-share-scarf", 3.3, gap: 48),
        scene("D9", "Hand-hold stroll", "dudu-hand-hold-stroll", 3.5, gap: 75),
        scene("D10", "Heart-eyes stare", "dudu-heart-eyes-stare", 3.2, gap: 75),
        scene("D11", "Back-to-back nap", "dudu-back-to-back-nap", 3.5, gap: 75),
        scene("D12", "Blanket peek", "dudu-blanket-peek", 3.5, gap: 75),
        scene("D13", "Heart-pop dance", "dudu-heart-pop-dance", 3.5, gap: 75, kind: .fun, anger: 0...0.4),
        scene("D14", "Tickle giggle", "dudu-tickle-giggle", 3.5, gap: 75, kind: .fun, anger: 0...0.4),
        scene("D15", "Fist bump", "dudu-fist-bump-heart", 3.3, gap: 95, kind: .fun, anger: 0...0.4),
        scene("D16", "Shy wiggle", "dudu-shy-wiggle", 3.5, gap: 90, kind: .fun, anger: 0...0.4),
        scene("D17", "Hammer bonk", "dudu-hammer-bonk", 2.6, gap: 100, kind: .tease, anger: 0.1...0.8, hammer: true, relief: 0),
        scene("D18", "Boxing spar", "dudu-boxing-spar", 2.9, gap: 75, kind: .fun, anger: 0...0.6, relief: 0),
    ]
}
