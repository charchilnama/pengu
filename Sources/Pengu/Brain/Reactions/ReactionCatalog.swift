import Foundation

/// Every reaction clip, in menu order. A new clip = a new file in Reactions/ + one line here.
enum ReactionCatalog {
    static let all: [any PetReaction.Type] = [
        LoveReaction.self,
        WinkReaction.self,
        StretchReaction.self,
        DanceReaction.self,
        ShiverReaction.self,
        HeadScratchReaction.self,
        ThinkingReaction.self,
        TypingReaction.self,
        WaitingReaction.self,
        TiredReaction.self,
        CelebrateReaction.self,
        SurprisedReaction.self,
    ]

    static func named(_ name: String) -> (any PetReaction.Type)? {
        all.first { $0.name == name } ?? CoupleClips.all.first { $0.name == name }
    }
}
