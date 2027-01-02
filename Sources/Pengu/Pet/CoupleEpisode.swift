import CoreGraphics
import Foundation

// Couple scenes as data (pure, Foundation only). The director (CoupleDirector) runs the steps; scene authors only
// describe what happens. Catalogue of scenes: docs/COUPLE_SCENES.md (IDs C1, A1, H1, S1, B1, W1, X1, E1, R1 ...).
//
// Clip naming: a `.play(base:)` step plays, on each pet, the clip named
//   "<base>-him" / "<base>-her"  when that clip exists (asymmetric scenes: he pokes, she reacts), otherwise "<base>".
// Every clip is written for the partner standing on the SCREEN RIGHT; the engine plays the "-l" variant (`Mirrored<R>`)
// on the pet whose partner stands on its left. So each clip type needs its Mirrored twin registered too.

/// How angry she is (0 calm ... 1 furious). Scenes read it as a requirement and change it with `.anger(delta:)`.
typealias CoupleAnger = Double

enum CoupleStepKind: Equatable, Sendable {
    /// Both play their clip for `seconds` (the step waits that long, plus a short settle).
    case play(base: String, seconds: Double)
    /// She throws something: like `.playAt`, but with an explicit clip for each of them.
    case toss(her: String, him: String, gap: CGFloat)
    /// She grabs him and throws him across the floor (real flight physics).
    case launch(gap: CGFloat)
    /// Both walk the same way at the same speed (`distance` design pt).
    case walkTogether(distance: CGFloat)
    /// Like `.play`, but first walks both pets to `gap` design pt between the window origins (the scene was authored for that
    /// distance) and waits until they stand still (at most ~4 s, then plays anyway).
    case playAt(base: String, seconds: Double, gap: CGFloat)
    /// `chaser` runs behind the other pet (~2x speed, hops) for `seconds`; the other runs away along the floor.
    case chase(chaser: CoupleRole, seconds: Double)
    /// `follower` trails `leader` at a distance for `seconds` while the leader walks on (glances back now and then).
    case follow(leader: CoupleRole, seconds: Double)
    /// `who` walks off alone `distance` design pt (stomping, angry walk); the other stays.
    case leaveAlone(who: CoupleRole, distance: CGFloat)
    /// Both stand side by side again (the one that is away walks back next to the other).
    case regroup
    /// Both sit down for `seconds` (cosy scenes, naps).
    case sit(seconds: Double)
    /// Nothing happens for `seconds` (a beat; the pets just stand facing each other).
    case wait(seconds: Double)
    /// Changes her anger by `delta` (clamped 0...1).
    case anger(delta: Double)
}

/// Which family a scene belongs to (the director picks a family first, then a scene by weight).
enum CoupleSceneKind: String, Sendable { case greeting, fun, tease, fight, makeUp, cozy, reaction }

struct CoupleEpisode: Equatable, Sendable {
    let id: String               // e.g. "C5"
    let title: String
    let kind: CoupleSceneKind
    let steps: [CoupleStepKind]
    var weight: Double = 1
    /// Only offered while her anger is in this range (fights need >= 0.5, make-ups need > 0.2, cosy scenes need < 0.3 ...).
    var angerRange: ClosedRange<Double> = 0...1
    /// Needs the "Hammer scenes" setting on.
    var usesHammer = false
    /// Needs both pets on one screen (all of them today; reserved for cross-screen scenes).
    var sameScreen = true
}

enum CoupleEpisodes {
    /// All scenes. Each group lives in its own file (one author each) and is listed here once.
    static var all: [CoupleEpisode] {
        CoupleEpisodesStory.all + CoupleEpisodesMishaps.all + CoupleEpisodesGames.all + CoupleEpisodesBoss.all + CoupleEpisodesCosy.all + CoupleEpisodesDudu.all
    }
    static func named(_ id: String) -> CoupleEpisode? { all.first { $0.id == id } }
}
