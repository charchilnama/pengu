import CoreGraphics
import Foundation

// Pure helpers for the vector effects overlay (no AppKit). Scenes are written in "prototype pixels"
// (a 400x480 canvas = 2x the 200x240 pt pet window); the overlay scales them by 0.5.

enum FX {
    static let W = 400.0, H = 480.0           // prototype canvas (px); the overlay draws it at 0.5 scale
    static let cx = 200.0, base = 428.0       // penguin centre x and feet y in prototype px (y down)

    static func clamp(_ v: Double, _ a: Double = 0, _ b: Double = 1) -> Double { min(b, max(a, v)) }
    static func seg(_ t: Double, _ a: Double, _ b: Double) -> Double { clamp((t - a) / (b - a)) }
    static func ease(_ t: Double) -> Double { t * t * (3 - 2 * t) }
    static func easeOut(_ t: Double) -> Double { 1 - pow(1 - t, 3) }
    static func backOut(_ t: Double) -> Double { let c = 1.9; return 1 + (c + 1) * pow(t - 1, 3) + c * pow(t - 1, 2) }
    static func lerp(_ a: Double, _ b: Double, _ k: Double) -> Double { a + (b - a) * k }
}

/// Seeded generator (same sequence for the same seed), like the prototype's `rng`.
struct FXRandom {
    private var s: UInt64
    init(seed: UInt64 = 7) { s = max(1, seed) }
    mutating func next() -> Double {
        s = (s &* 16807) % 2147483647
        return Double(s) / 2147483647
    }
}

/// Damped spring: x'' = k (target - x) - c x' + f.
struct Spring {
    var k: Double, c: Double, x: Double = 0, v: Double = 0
    init(_ k: Double, _ c: Double, x: Double = 0) { self.k = k; self.c = c; self.x = x }
    @discardableResult
    mutating func step(_ dt: Double, target: Double = 0, force: Double = 0) -> Double {
        let a = k * (target - x) - c * v + force
        v += a * dt; x += v * dt
        return x
    }
}

/// RGB colour (0...1) with hex init and mixing, for shaded art.
struct FXColor: Equatable {
    var r: Double, g: Double, b: Double, a: Double = 1
    init(r: Double, g: Double, b: Double, a: Double = 1) { self.r = r; self.g = g; self.b = b; self.a = a }
    init(_ hex: UInt32, a: Double = 1) {
        r = Double((hex >> 16) & 255) / 255; g = Double((hex >> 8) & 255) / 255; b = Double(hex & 255) / 255; self.a = a
    }
    static let white = FXColor(0xffffff), black = FXColor(0x000000)
    func mixed(_ o: FXColor, _ k: Double) -> FXColor {
        FXColor(r: r + (o.r - r) * k, g: g + (o.g - g) * k, b: b + (o.b - b) * k, a: a + (o.a - a) * k)
    }
    func alpha(_ x: Double) -> FXColor { FXColor(r: r, g: g, b: b, a: x) }
    var cg: CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
}
