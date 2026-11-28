import CoreGraphics
import Foundation

/// Which scenes exist, how they are named for `PetEvent.react("fall.cool")`, and the drop -> scene choice (pure, tested).
@MainActor
enum FallDirector {
    static let all: [FallScene.Type] = [CoolDropScene.self, RescuePlaneScene.self, PropellerHatScene.self, HeroCapeScene.self]
    /// Drops from at least this height (pt) play a scene; smaller ones play the squash hop.
    static let sceneHeight: CGFloat = 55
    static let planeHeight: CGFloat = 75

    static func named(_ name: String) -> FallScene.Type? {
        let key = name.hasPrefix("fall.") ? String(name.dropFirst(5)) : name
        return (all + [SmallDropScene.self]).first { $0.id == key }
    }

    /// Weighted random choice. Rescue plane only from >= 75 pt and never twice in a row. nil = no scene (small drop).
    static func pick(height: CGFloat, last: String?, roll: Double) -> FallScene.Type? {
        guard height >= sceneHeight else { return nil }
        var pool: [(FallScene.Type, Double)] = [(CoolDropScene.self, 3), (PropellerHatScene.self, 2.5), (HeroCapeScene.self, 2.5)]
        if height >= planeHeight && last != RescuePlaneScene.id { pool.append((RescuePlaneScene.self, 2)) }
        let total = pool.reduce(0) { $0 + $1.1 }
        var r = roll * total
        for (t, w) in pool { if r < w { return t }; r -= w }
        return pool.last?.0
    }
}

/// Small drop (< 55 pt): a cute squash hop, dust puffs and "boing!".
final class SmallDropScene: FallScene {
    override class var id: String { "small" }
    override class var title: String { "Boing" }
    override class var duration: Double { 1.0 }
    override class var landTime: Double { 0 }
    override func setup() {
        body.st.x = -0.14; body.st.v = -2
        body.hopV = -330; body.hopOn = true
        particles.dust(x: FX.cx - 52, y: FX.base + 3, dir: -1, n: 4); particles.dust(x: FX.cx + 52, y: FX.base + 3, dir: 1, n: 4)
        say(0.05, "boing!", 296, 118, rot: 0.1, size: 20, dur: 0.7)
    }
    override func fixedStep(_ dt: Double) {
        body.st.step(dt, target: 0)
        if body.hopStep(dt) {
            particles.dust(x: FX.cx - 52, y: FX.base + 3, dir: -1, n: 2, scale: 0.7); particles.dust(x: FX.cx + 52, y: FX.base + 3, dir: 1, n: 2, scale: 0.7)
            body.st.v -= 1.2
        }
        drive = BodyDrive(dy: body.hopY, squash: body.st.x)
        var e = ReactionPose()
        e.happyEyes = FX.seg(t, 0.05, 0.2) * (1 - FX.seg(t, 0.7, 0.95))
        e.flipperRaiseL = 0.5 * e.happyEyes; e.flipperRaiseR = 0.5 * e.happyEyes
        extras = e
    }
}
