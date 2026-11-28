import CoreGraphics
import Foundation

/// Pure decisions for the drag / throw visuals (no drawing, no AppKit): what mood the held pet has, when shaking makes it
/// dizzy, which comic text an impact gets. Units: points and pt/s (the prototype's px/s are 2x).
enum DragLogic {
    // shake
    static let shakeSpeed = 190.0        // pt/s: below this the pointer counts as still on that axis
    static let shakeReversals = 4        // direction reversals ...
    static let shakeWindow = 1.0         // ... within this many seconds
    static let shakeDizzyHold = 1.5      // s the dizzy look lasts after the last qualifying reversal
    // held mood
    static let worriedHeight = 75.0      // pt above the floor
    static let worriedSpeed = 400.0      // pt/s
    static let surprisedHeight = 35.0
    // throws and impacts
    static let rocketSpeed = 1150.0
    static let launchTextSpeed = 275.0
    static let hardImpact = 325.0        // pt/s into a surface: stars, dizzy get-up, stick
    static let starburstSpeed = 325.0
    static let dustSpeed = 60.0
    static let getUpDizzy = 1.5          // s of dizzy get-up after a hard impact

    enum HeldMood: Equatable { case calm, surprised, worried }

    static func heldMood(height: Double, speed: Double) -> HeldMood {
        if height > worriedHeight || speed > worriedSpeed { return .worried }
        if height < surprisedHeight { return .surprised }
        return .calm
    }

    /// A hard hit (>= 325 pt/s into a surface) leaves the pet dizzy while it gets up.
    static func dizzyAfter(impact: Double) -> Bool { impact >= hardImpact }

    enum Surface { case floor, wall, ceiling }

    struct Say: Equatable { var text: String; var size: Double }

    /// Comic text for the launch of a throw (nil = none). Sizes are the prototype's scale x 18.
    static func launchText(speed: Double, rocket: Bool) -> Say? {
        guard speed >= launchTextSpeed else { return nil }
        return rocket ? Say(text: "ZOOM!", size: 19) : Say(text: "WHEE!", size: 17)
    }

    /// Comic text for an impact. `sticks` = it will stick (splat / bonk), `firstRocketBounce` = first floor hit of a rocket.
    static func impactText(speed: Double, surface: Surface, sticks: Bool, firstRocketBounce: Bool) -> Say? {
        switch surface {
        case .floor:
            if firstRocketBounce || speed >= 550 { return Say(text: "BONK!", size: firstRocketBounce ? 23 : 20) }
            if speed >= 225 { return Say(text: "BOING!", size: 17) }
            if speed >= 165 { return Say(text: "boing", size: 11) }
            return nil
        case .wall:
            return sticks ? Say(text: "SPLAT!", size: 21) : Say(text: "BOING!", size: 15)
        case .ceiling:
            return sticks ? Say(text: "BONK!", size: 22) : Say(text: "BOING!", size: 15)
        }
    }
}

/// Counts pointer direction reversals: 4 within a second = shaking.
struct ShakeDetector {
    private(set) var reversals: [Double] = []
    private var lastX = 0.0, lastY = 0.0

    /// Feed the pointer velocity (pt/s) with a time stamp (s). Returns true while the pointer is shaking.
    mutating func feed(t: Double, vx: Double, vy: Double) -> Bool {
        let sx: Double = abs(vx) > DragLogic.shakeSpeed ? (vx > 0 ? 1 : -1) : 0
        let sy: Double = abs(vy) > DragLogic.shakeSpeed ? (vy > 0 ? 1 : -1) : 0
        if sx != 0 && sx != lastX { if lastX != 0 { reversals.append(t) }; lastX = sx }
        if sy != 0 && sy != lastY { if lastY != 0 { reversals.append(t) }; lastY = sy }
        reversals.removeAll { t - $0 >= DragLogic.shakeWindow }
        return reversals.count >= DragLogic.shakeReversals
    }

    mutating func reset() { reversals = []; lastX = 0; lastY = 0 }
}

/// The per-frame motion the scene reads (a copy of the relevant `PetMotion` fields, so scripts can drive it too).
struct DragInput: Equatable {
    var dragging = false
    var airborne = false
    var stuck = false
    var cursorVel = CGVector.zero      // pt/s, y up
    var height = 0.0                   // pt above the floor
    var flightVel = CGVector.zero      // pt/s, y up
    var spin = 0.0                     // rad/s, + = clockwise

    init() {}
    init(_ m: PetMotion) {
        dragging = m.dragging; airborne = m.airborne; stuck = m.stuck
        cursorVel = m.dragVelocity; height = Double(m.heightAboveFloor)
        flightVel = m.flightVelocity; spin = m.spin
    }
}
