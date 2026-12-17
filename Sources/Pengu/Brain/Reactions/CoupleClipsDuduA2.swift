import Foundation
import simd

enum CoupleClipsDuduA2 {
    static let all: [any PetReaction.Type] = CosyKit.duo(DuduBigSqueeze.self) + CosyKit.duo(DuduSorryHug.self)
}

enum DuduBigSqueeze: CosyDuo {
    static let base = "dudu-big-squeeze"
    static let title = "Dudu: big squeeze"
    static let duration = 5.0
    static func pose(him: Bool, t: Double) -> ReactionPose { ReactionPose() }
}

enum DuduSorryHug: CosyDuo {
    static let base = "dudu-sorry-hug"
    static let title = "Dudu: sorry hug"
    static let duration = 5.4
    static func pose(him: Bool, t: Double) -> ReactionPose { ReactionPose() }
}
