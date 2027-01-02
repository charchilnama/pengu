import Foundation

// She throws things at him. Every throw is a combination: style x item x how he takes it. Both clips share one timeline and
// one flight path: her window draws the item for the first half of the way, his window for the second half.
// Written, like all couple clips, for a partner on the SCREEN RIGHT.

enum ThrowOutcome: String, Sendable { case hit, splat, duck, catchIt = "catch" }

protocol ThrowStyle { static var id: String { get }; static var flightTime: Double { get } }
enum Overhand: ThrowStyle { static let id = "over"; static let flightTime = 0.45 }
enum Lob: ThrowStyle { static let id = "lob"; static let flightTime = 0.72 }
enum SpinThrow: ThrowStyle { static let id = "spin"; static let flightTime = 0.32 }

/// mass = how hard it hits him, bounce = restitution, drag = how fast it stops on the floor, rolls = round enough to roll.
protocol ThrowItem {
    static var id: String { get }; static var kind: SpriteKind { get }; static var size: Double { get }; static var spin: Double { get }
    static var mass: Double { get }; static var bounce: Double { get }; static var drag: Double { get }; static var rolls: Bool { get }
}
extension ThrowItem { static var rolls: Bool { false } }
enum SnowballItem: ThrowItem { static let id = "snowball"; static let kind = SpriteKind.snowball; static let size = 0.7, spin = 7.0, mass = 0.45, bounce = 0.2, drag = 6.0 }
enum PieItem: ThrowItem { static let id = "pie"; static let kind = SpriteKind.pie; static let size = 0.75, spin = 0.0, mass = 0.5, bounce = 0.25, drag = 7.0 }
enum FishItem: ThrowItem { static let id = "fish"; static let kind = SpriteKind.fish; static let size = 0.8, spin = 11.0, mass = 0.5, bounce = 0.45, drag = 3.0 }
enum PanItem: ThrowItem { static let id = "pan"; static let kind = SpriteKind.fryingPan; static let size = 0.9, spin = 13.0, mass = 0.95, bounce = 0.3, drag = 6.0 }
enum BallItem: ThrowItem { static let id = "ball"; static let kind = SpriteKind.ball; static let size = 0.6, spin = 9.0, mass = 0.35, bounce = 0.78, drag = 0.7; static let rolls = true }
enum BouquetItem: ThrowItem { static let id = "bouquet"; static let kind = SpriteKind.bouquet; static let size = 0.85, spin = 3.0, mass = 0.2, bounce = 0.15, drag = 8.0 }
enum AnvilItem: ThrowItem { static let id = "anvil"; static let kind = SpriteKind.anvil; static let size = 0.9, spin = 1.0, mass = 1.4, bounce = 0.12, drag = 12.0 }

protocol ThrowResult { static var outcome: ThrowOutcome { get } }
enum Hits: ThrowResult { static let outcome = ThrowOutcome.hit }
enum Splats: ThrowResult { static let outcome = ThrowOutcome.splat }
enum Ducks: ThrowResult { static let outcome = ThrowOutcome.duck }
enum Catches: ThrowResult { static let outcome = ThrowOutcome.catchIt }

/// The thrown thing at one instant, in her frame: x measured from HER toward him, y above the floor.
struct ThrownBody: Equatable { var x, y, vx, vy, rot, spin: Double }

enum ThrowKit {
    /// Window origins this far apart (design pt) when she throws, and the same distance in model units.
    static let gap = 150.0
    static let distance = 3.33
    static let release = 0.8, duration = 3.0
    /// Units/s^2 (the same pull as a dragged-and-thrown pet).
    static let gravity = 18.0
    static func arrive<S: ThrowStyle>(_: S.Type) -> Double { release + S.flightTime }

    /// Steps a loose body under gravity: floor bounces, friction, rolling, and the two window edges as walls.
    static func fall(_ b: inout ThrownBody, for seconds: Double, rest: Double, bounce: Double, drag: Double, rolls: Bool) {
        var left = seconds
        while left > 0 {
            let dt = min(left, 1.0 / 120); left -= dt
            b.vy -= gravity * dt
            b.x += b.vx * dt; b.y += b.vy * dt; b.rot += b.spin * dt
            if b.y <= rest {
                b.y = rest
                if b.vy < -1.4 { b.vy = -b.vy * bounce; b.vx *= 0.75; b.spin *= 0.6 }
                else {
                    b.vy = 0
                    let slow = exp(-drag * dt); b.vx *= slow
                    b.spin = rolls ? -b.vx / rest : b.spin * exp(-10 * dt)
                    if !rolls { b.rot += ((b.rot / (2 * .pi)).rounded() * 2 * .pi - b.rot) * (1 - exp(-14 * dt)) }   // flat things lie flat
                }
            }
            let low = -1.5, high = distance + 1.6
            if b.x < low || b.x > high { b.x = min(max(b.x, low), high); b.vx = -0.5 * b.vx }
        }
    }

    /// Where the item is at time t; nil before the release, after a catch, and once a snowball has burst.
    /// Both windows compute the same path and each draws its own half.
    static func item<S: ThrowStyle, I: ThrowItem>(_ t: Double, _: S.Type, _: I.Type, _ outcome: ThrowOutcome) -> ThrownBody? {
        guard t >= release else { return nil }
        let T = S.flightTime, x0 = 0.6, y0 = 1.35
        let x1 = distance - 0.45, y1 = outcome == .catchIt ? 1.15 : 1.75
        let vx = (x1 - x0) / T, vy0 = (y1 - y0 + gravity * T * T / 2) / T, w = -I.spin
        let u = t - release
        // A ducked throw never meets him: it stays on its own path.
        let flown = outcome == .duck ? u : min(u, T)
        var b = ThrownBody(x: x0 + vx * flown, y: y0 + vy0 * flown - gravity * flown * flown / 2, vx: vx, vy: vy0 - gravity * flown, rot: w * flown, spin: w)
        let rest = 0.38 * I.size
        if outcome == .duck {
            if u <= T * 1.25 { return b }
            let from = T * 1.25
            b = ThrownBody(x: x0 + vx * from, y: y0 + vy0 * from - gravity * from * from / 2, vx: vx, vy: vy0 - gravity * from, rot: w * from, spin: w)
            fall(&b, for: u - from, rest: rest, bounce: I.bounce, drag: I.drag, rolls: I.rolls)
            return b
        }
        guard u > T else { return b }
        if outcome == .catchIt { return nil }
        if I.id == "snowball" && outcome == .splat { return nil }
        // Rebound off him: springy things fly back, heavy ones just drop at his feet.
        b.vx = -vx * (I.id == "anvil" ? 0.05 : 0.12 + 0.35 * I.bounce)
        b.vy = I.id == "anvil" ? 0 : 1.5 + 4.5 * I.bounce
        b.spin = -0.7 * w
        fall(&b, for: u - T, rest: rest, bounce: I.bounce, drag: I.drag, rolls: I.rolls)
        return b
    }

    /// The pieces of a burst snowball, `age` seconds after it hit.
    static func shards(age: Double) -> [ThrownBody] {
        (0..<7).map { i in
            let a = Double(i) / 7 * 2 * .pi + Hash.signed(i * 13)
            let speed = 3.0 + 1.5 * Hash.signed(i * 31 + 5)
            var b = ThrownBody(x: distance - 0.45, y: 1.75, vx: speed * cos(a) * 0.8, vy: speed * sin(a) + 2, rot: 0, spin: 8 * Hash.signed(i * 17))
            fall(&b, for: age, rest: 0.07, bounce: 0.2, drag: 9, rolls: false)
            return b
        }
    }

    /// Damped wobble after a blow: starts at 1, rings down.
    static func ring(_ age: Double, decay: Double, hz: Double) -> Double { age < 0 ? 0 : exp(-decay * age) * cos(2 * .pi * hz * age) }
}

/// Her: winds up (overhand, underarm lob or a spin), lets go, then laughs, sulks or blushes.
enum Toss<S: ThrowStyle, I: ThrowItem, O: ThrowResult>: PetReaction {
    static var name: String { "toss-\(S.id)-\(I.id)-\(O.outcome.rawValue)" }
    static var title: String { "Throw: \(I.id)" }
    static var duration: Double { ThrowKit.duration }
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let r = ThrowKit.release
        let on = Ease.bump(t, 0.0, 0.2, 2.7, 3.0)
        let wind = Ease.bump(t, 0.1, 0.55, r - 0.12, r)
        let follow = Ease.bump(t, r - 0.08, r + 0.06, r + 0.3, r + 0.55)
        let recoil = t < r ? 0 : sin(2 * .pi * 2.6 * (t - r)) * exp(-5 * (t - r))
        p.rootYaw = 0.45 * on; p.headYaw = 0.25 * on; p.gazeX = 0.8 * on
        p.browL = 0.6 * wind; p.browR = p.browL
        switch S.id {
        case "over":
            p.flipperRaiseL = 1.5 * wind + 0.4 * follow; p.flipperSwingL = 0.6 * wind - 1.2 * follow
            p.bodyLean = -0.16 * wind + 0.24 * follow; p.squash = 0.06 * wind - 0.06 * follow
        case "lob":
            p.flipperRaiseL = 0.3 * wind + 1.3 * follow; p.flipperSwingL = 0.9 * wind - 1.3 * follow
            p.flipperRaiseR = p.flipperRaiseL; p.flipperSwingR = p.flipperSwingL
            p.squash = -0.12 * wind + 0.1 * follow; p.rootY = 0.12 * follow
        default:   // spin
            p.rootYaw += 2 * .pi * Ease.smooth(t, 0.15, r)
            p.flipperRaiseL = 1.3 * Ease.bump(t, 0.15, 0.35, r, r + 0.3); p.flipperRaiseR = p.flipperRaiseL
            p.rootY = 0.15 * Ease.bump(t, 0.2, 0.45, 0.55, r)
        }
        p.rootX = 0.1 * follow - 0.08 * wind
        p.bodyLean += 0.1 * recoil; p.squash += 0.05 * recoil
        // Aftermath.
        let after = Ease.bump(t, 1.5, 1.7, 2.6, 2.9)
        switch O.outcome {
        case .hit, .splat:
            p.happyEyes = after; p.beakOpen = 0.14 * after * abs(Ease.wave(t, hz: 3))
            p.rootY += 0.1 * after * abs(Ease.wave(t, hz: 2.5))
        case .duck:
            p.browL = max(p.browL, after); p.browR = p.browL; p.rootY -= 0.04 * after * abs(Ease.wave(t, hz: 5))
            p.flipperRaiseL += 0.9 * after; p.flipperRaiseR += 0.9 * after
        case .catchIt:
            p.blush = after; p.happyEyes = 0.8 * after; p.headRoll = -0.16 * after
        }
        var sprites: [ReactionSprite] = []
        if t < r {   // held, then raised with the flipper
            let pop = Ease.smooth(t, 0.05, 0.25)
            let turn = S.id == "spin" ? cos(2 * .pi * Ease.smooth(t, 0.15, r)) : 1   // held item goes round with her
            sprites.append(ReactionSprite(kind: I.kind, anchor: .root, x: (0.75 - 0.2 * wind) * turn, y: 1.25 + (S.id == "over" ? 0.75 : -0.15) * wind,
                                          z: turn > 0 ? 1.0 : -0.6, size: I.size * pop, alpha: pop))
        } else if let b = ThrowKit.item(t, S.self, I.self, O.outcome), b.x <= ThrowKit.distance / 2 {
            sprites.append(ReactionSprite(kind: I.kind, anchor: .root, x: b.x, y: b.y, z: 1.0, size: I.size,
                                          rotation: b.rot, alpha: 1 - Ease.smooth(t, 2.75, 3.0)))
        }
        p.sprites = sprites
        return p
    }
}

/// Him: sees it coming, then gets bonked, splattered, ducks or catches it.
enum Got<S: ThrowStyle, I: ThrowItem, O: ThrowResult>: PetReaction {
    static var name: String { "got-\(S.id)-\(I.id)-\(O.outcome.rawValue)" }
    static var title: String { "Gets thrown at: \(I.id)" }
    static var duration: Double { ThrowKit.duration }
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let a = ThrowKit.arrive(S.self), m = I.mass
        let on = Ease.bump(t, 0.0, 0.3, 2.7, 3.0)
        p.rootYaw = 0.4 * on; p.headYaw = 0.3 * on; p.gazeX = 0.8 * on
        p.eyeOpen = 1 + 0.18 * Ease.bump(t, ThrowKit.release, ThrowKit.release + 0.1, a - 0.1, a)
        // His eyes and head follow the thing through the air.
        if t < a, let b = ThrowKit.item(t, S.self, I.self, O.outcome) { p.headPitch = -0.12 * (b.y - 1.75) * on }
        var sprites: [ReactionSprite] = []
        switch O.outcome {
        case .hit, .splat:
            let age = t - a
            let hit = Ease.smooth(t, a, a + 0.05), settle = 1 - Ease.smooth(t, 2.4, 2.9)
            // Knocked back by its weight, then wobbles like a spring; an anvil keeps him flat for a moment.
            let push = age > 0 ? (1 - exp(-10 * age)) : 0
            p.rootX = -0.38 * m * push * settle
            p.squash = -0.24 * m * ThrowKit.ring(age, decay: I.id == "anvil" ? 2.2 : 6, hz: I.id == "anvil" ? 1.4 : 3.2) * hit
            p.bodyLean = -0.3 * m * ThrowKit.ring(age, decay: 3.5, hz: 1.8) * hit
            p.headRoll = 0.3 * m * ThrowKit.ring(age - 0.08, decay: 2.5, hz: 2.1) * settle
            p.rootY = 0.22 * m * max(0, sin(.pi * min(1, max(0, age) / 0.25)))
            p.squeeze = Ease.bump(t, a - 0.02, a + 0.04, a + 0.5, a + 0.8)
            p.flipperRaiseL = 1.1 * hit * exp(-3 * max(0, age)) * min(1.2, m + 0.4); p.flipperRaiseR = p.flipperRaiseL
            let flash = Ease.bump(t, a - 0.02, a + 0.04, a + 0.14, a + 0.3)
            if flash > 0.01 { sprites.append(ReactionSprite(kind: .impact, anchor: .root, x: 0.4, y: 1.8, z: 1.1, size: 0.5 + 0.4 * m, alpha: flash)) }
            let dazed = Ease.bump(t, a + 0.15, a + 0.35, 2.4, 2.8)
            if O.outcome == .splat {
                let goo = Ease.bump(t, a, a + 0.05, 2.4, 2.9)
                if goo > 0.01 {   // sticks, then slides down his face
                    let slide = Ease.smooth(t, a + 0.3, 2.9)
                    sprites.append(ReactionSprite(kind: I.id == "pie" ? .creamDab : .puff, anchor: .head, x: 0.12, y: -0.05 - 0.45 * slide * slide,
                                                  z: 1.25, size: 0.95 - 0.2 * slide, alpha: goo))
                }
            } else if m > 0.4, dazed > 0.01 {
                sprites.append(ReactionSprite(kind: .dizzyStars, anchor: .head, x: 0, y: 0.75, z: 0.5, size: 1.0, rotation: t * 3, alpha: dazed))
            }
        case .duck:
            let low = Ease.bump(t, a - 0.22, a - 0.06, a + 0.3, a + 0.55)
            p.squash = -0.3 * low + 0.08 * ThrowKit.ring(t - a - 0.55, decay: 7, hz: 3) * Ease.smooth(t, a + 0.5, a + 0.6)
            p.bodyLean = 0.12 * low; p.headPitch += 0.2 * low
            p.happyEyes = Ease.bump(t, a + 0.6, a + 0.8, 2.5, 2.8)
            p.tongue = p.happyEyes; p.beakOpen = 0.12 * p.happyEyes
        case .catchIt:
            let hold = Ease.bump(t, a - 0.22, a - 0.04, 2.7, 3.0)
            let give = ThrowKit.ring(t - a, decay: 7, hz: 2.6) * Ease.smooth(t, a, a + 0.04)   // absorbs the catch
            p.flipperSwingL = -1.1 * hold; p.flipperSwingR = p.flipperSwingL
            p.flipperRaiseL = 0.6 * hold; p.flipperRaiseR = p.flipperRaiseL
            p.rootX = -0.16 * m * give; p.squash = -0.16 * give; p.bodyLean = -0.14 * give
            p.happyEyes = Ease.bump(t, a + 0.3, a + 0.5, 2.6, 2.9); p.blush = 0.7 * p.happyEyes
            p.rootY = 0.14 * abs(Ease.wave(t, hz: 2.5)) * Ease.bump(t, 1.9, 2.1, 2.4, 2.6)
            if t >= a { sprites.append(ReactionSprite(kind: I.kind, anchor: .root, x: 0.45 + p.rootX, y: 1.15 + p.rootY - 0.2 * give, z: 1.15, size: I.size, alpha: 1 - Ease.smooth(t, 2.6, 2.9), flipX: true)) }
        }
        if let b = ThrowKit.item(t, S.self, I.self, O.outcome), b.x > ThrowKit.distance / 2 {
            sprites.append(ReactionSprite(kind: I.kind, anchor: .root, x: ThrowKit.distance - b.x, y: b.y, z: 1.0, size: I.size,
                                          rotation: -b.rot, alpha: 1 - Ease.smooth(t, 2.75, 3.0), flipX: true))
        }
        if I.id == "snowball", O.outcome == .splat, t > a {
            let fade = 1 - Ease.smooth(t, a + 0.8, a + 1.3)
            if fade > 0.01 {
                for b in ThrowKit.shards(age: t - a) {
                    sprites.append(ReactionSprite(kind: .snowball, anchor: .root, x: ThrowKit.distance - b.x, y: b.y, z: 1.2, size: 0.22, rotation: -b.rot, alpha: fade))
                }
            }
        }
        p.sprites = sprites
        return p
    }
}

/// She grabs him and heaves (the director launches him into a real throw at `launchAt`).
enum ThrowHimHer: PetReaction {
    static let name = "throwhim-her", title = "Throw him: her", duration = 3.0
    static let launchAt = 0.95
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let on = Ease.bump(t, 0.0, 0.2, 2.7, 3.0)
        let grab = Ease.bump(t, 0.15, 0.45, launchAt - 0.15, launchAt)
        let heave = Ease.bump(t, launchAt - 0.12, launchAt, launchAt + 0.25, launchAt + 0.6)
        p.rootYaw = 0.6 * on; p.headYaw = 0.25 * on
        p.flipperSwingL = -1.2 * grab - 0.4 * heave; p.flipperSwingR = p.flipperSwingL
        p.flipperRaiseL = 0.5 * grab + 1.6 * heave; p.flipperRaiseR = p.flipperRaiseL
        p.squash = -0.2 * grab + 0.14 * heave; p.rootX = 0.25 * grab; p.bodyLean = 0.18 * grab - 0.2 * heave
        p.browL = grab; p.browR = grab
        let laugh = Ease.bump(t, 1.5, 1.8, 2.6, 2.9)
        p.happyEyes = laugh; p.beakOpen = 0.14 * laugh * abs(Ease.wave(t, hz: 3)); p.rootY = 0.12 * laugh * abs(Ease.wave(t, hz: 2.5))
        return p
    }
}

enum ThrowHimHim: PetReaction {
    static let name = "throwhim-him", title = "Throw him: him", duration = 0.95
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let up = Ease.smooth(t, 0.35, 0.9)
        p.rootYaw = 0.4 * Ease.smooth(t, 0, 0.2)
        p.eyeOpen = 1 + 0.2 * up; p.beakOpen = 0.12 * up
        p.rootY = 0.3 * up; p.rootRoll = 0.2 * up * Ease.wave(t, hz: 4)
        p.flipperRaiseL = 1.1 * up; p.flipperRaiseR = p.flipperRaiseL
        return p
    }
}

protocol LeapEffect { static var id: Int { get } }
enum LeapDust: LeapEffect { static let id = 0 }
enum LeapSpin: LeapEffect { static let id = 1 }
enum LeapHearts: LeapEffect { static let id = 2 }
enum LeapStars: LeapEffect { static let id = 3 }

/// Extras while hopping over the other penguin (the hop itself is the window moving; it lands at about 0.65 s).
enum LeapClip<E: LeapEffect>: PetReaction {
    static var name: String { "leap-\(E.id)" }
    static var title: String { "Leap \(E.id)" }
    static var duration: Double { 1.05 }
    static var staysStill: Bool { false }
    static func pose(at t: Double) -> ReactionPose {
        var p = ReactionPose()
        let air = Ease.bump(t, 0.0, 0.12, 0.5, 0.65)
        let land = Ease.bump(t, 0.6, 0.68, 0.74, 0.92)
        p.squash = 0.14 * air - 0.24 * ThrowKit.ring(t - 0.65, decay: 9, hz: 3.5) * Ease.smooth(t, 0.62, 0.67)
        p.flipperRaiseL = 1.4 * air; p.flipperRaiseR = p.flipperRaiseL
        p.happyEyes = air
        var s: [ReactionSprite] = []
        for side in [-1.0, 1.0] where land > 0.01 {
            s.append(ReactionSprite(kind: .dustPuff, anchor: .root, x: side * (0.65 + 0.35 * Ease.smooth(t, 0.6, 1.0)), y: 0.2, z: 0.8,
                                    size: 0.55, alpha: land, flipX: side < 0))
        }
        switch E.id {
        case 1: p.rootYaw = 2 * .pi * Ease.smooth(t, 0.04, 0.6)
        case 2, 3:
            for i in 0..<4 {
                let u = (t - 0.08 - Double(i) * 0.1) / 0.55
                guard u > 0, u < 1 else { continue }
                s.append(ReactionSprite(kind: E.id == 2 ? .heartSmall : .star, anchor: .root, x: (i % 2 == 0 ? 1.0 : -1.0) * (0.85 + 0.25 * Double(i / 2)), y: 0.5 - 0.35 * u,
                                        z: 0.4, size: 0.3, rotation: 2 * u, alpha: 1 - u))
            }
        default:
            if air > 0.01 { s.append(ReactionSprite(kind: .speedLines, anchor: .root, x: 0, y: 0.1, z: -0.2, size: 0.9, rotation: .pi / 2, alpha: air)) }
        }
        p.sprites = s
        return p
    }
}

enum ThrowClips {
    private static func both<I: ThrowItem, O: ThrowResult>(_: I.Type, _: O.Type) -> [any PetReaction.Type] {
        func one<S: ThrowStyle>(_: S.Type) -> [any PetReaction.Type] {
            [Toss<S, I, O>.self, Mirrored<Toss<S, I, O>>.self, Got<S, I, O>.self, Mirrored<Got<S, I, O>>.self]
        }
        return one(Overhand.self) + one(Lob.self) + one(SpinThrow.self)
    }

    /// Which ways each item can end.
    private static let table: [(item: String, outcomes: [ThrowOutcome])] = [
        ("snowball", [.splat, .duck, .catchIt]), ("pie", [.splat, .duck]), ("fish", [.hit, .duck, .catchIt]),
        ("pan", [.hit, .duck]), ("ball", [.hit, .duck, .catchIt]), ("bouquet", [.hit, .catchIt]), ("anvil", [.hit, .duck]),
    ]

    static let clips: [any PetReaction.Type] = both(SnowballItem.self, Splats.self) + both(SnowballItem.self, Ducks.self) + both(SnowballItem.self, Catches.self)
        + both(PieItem.self, Splats.self) + both(PieItem.self, Ducks.self)
        + both(FishItem.self, Hits.self) + both(FishItem.self, Ducks.self) + both(FishItem.self, Catches.self)
        + both(PanItem.self, Hits.self) + both(PanItem.self, Ducks.self)
        + both(BallItem.self, Hits.self) + both(BallItem.self, Ducks.self) + both(BallItem.self, Catches.self)
        + both(BouquetItem.self, Hits.self) + both(BouquetItem.self, Catches.self)
        + both(AnvilItem.self, Hits.self) + both(AnvilItem.self, Ducks.self)

    static let all: [any PetReaction.Type] = clips + [
        ThrowHimHer.self, Mirrored<ThrowHimHer>.self, ThrowHimHim.self, Mirrored<ThrowHimHim>.self,
        LeapClip<LeapDust>.self, LeapClip<LeapSpin>.self, LeapClip<LeapHearts>.self, LeapClip<LeapStars>.self,
    ]

    /// A random throw: every item equally likely, then a style and an ending. `avoid` = the item thrown last.
    static func random(avoid: String?) -> (her: String, him: String, item: String) {
        let pick = table.filter { $0.item != avoid }.randomElement()!
        let tail = "\(["over", "lob", "spin"].randomElement()!)-\(pick.item)-\(pick.outcomes.randomElement()!.rawValue)"
        return ("toss-" + tail, "got-" + tail, pick.item)
    }
}
