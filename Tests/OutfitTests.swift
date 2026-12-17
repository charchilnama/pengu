import CoreGraphics
import Foundation
import simd

// Outfit tests: slot rules, catalog, persistence round trip, per-scene suppression, random, reset, the store, the overlay
// effect (fades, springs, wear list for the renderer, no 2D drawing), the 3D meshes (budget, finite, skinning, slots, sway) and the
// 2D thumbnails. No Metal, no screen.

@MainActor var failures = 0
@MainActor func check(_ ok: Bool, _ msg: String) { if !ok { failures += 1; print("FAIL:", msg) } }

struct Seq { var vals: [Double]; var i = 0
    mutating func next() -> Double { defer { i = (i + 1) % vals.count }; return vals[i] } }

nonisolated(unsafe) var suites: [String] = []
func freshDefaults() -> UserDefaults {
    let name = "pengu.outfit.tests." + UUID().uuidString
    suites.append(name)
    let d = UserDefaults(suiteName: name)!
    d.removePersistentDomain(forName: name)
    return d
}

@MainActor func testCatalogAndSlots() {
    let ids = OutfitLogic.catalog.map(\.id)
    check(ids.count == 10 && Set(ids).count == 10, "10 unique items")
    check(Set(ids) == ["beanie", "partyhat", "tophat", "headphones", "sunglasses", "roundglasses", "scarf", "bowtie", "backpack", "hairbow"], "catalog ids")
    check(OutfitLogic.items(in: .head).map(\.id) == ["beanie", "partyhat", "tophat", "headphones", "hairbow"], "head slot shares hats and headphones")
    check(OutfitLogic.items(in: .face).count == 2 && OutfitLogic.items(in: .neck).count == 2 && OutfitLogic.items(in: .back).count == 1, "slot sizes")
    check(OutfitLogic.item("scarf")?.layers == [.behind, .front] && OutfitLogic.item("backpack")?.layers == [.behind, .front], "thumbnail layers (2D art only)")
    check(Set(OutfitMeshes.ids) == Set(ids), "every catalog item has a 3D mesh and vice versa")
    check(OutfitSlot.allCases == [.head, .face, .neck, .back], "slot order")

    var s = OutfitState()
    check(!s.hasItems && s.hideInScenes, "empty by default, hide on")
    check(s.equip("beanie") && s.itemID(.head) == "beanie", "equip beanie")
    check(s.equip("headphones") && s.itemID(.head) == "headphones" && s.worn.count == 1, "headphones replace the hat (one item per slot)")
    check(s.equip("sunglasses") && s.equip("scarf") && s.equip("backpack") && s.worn.count == 4, "four slots")
    check(!s.equip("nope") && s.worn.count == 4, "unknown id ignored")
    check(s.wornItems.map(\.id) == ["headphones", "sunglasses", "scarf", "backpack"], "worn items in slot order")
    check(s.isWearing("scarf") && !s.isWearing("bowtie"), "isWearing")
    s.equip("bowtie")
    check(s.itemID(.neck) == "bowtie" && !s.isWearing("scarf"), "bow tie replaces scarf")
    s.clear(.face)
    check(s.itemID(.face) == nil && s.worn.count == 3, "clear slot")
    s.hideInScenes = false
    s.reset()
    check(!s.hasItems && !s.hideInScenes, "reset clears items, keeps the hide switch")
}

@MainActor func testPersistence() {
    let d = freshDefaults()
    check(OutfitState.load(from: d) == OutfitState(), "nothing saved -> empty, hide default true")
    check(d.object(forKey: "pengu.pref.outfit.hideInScenes") == nil, "key absent until saved")
    var s = OutfitState(); s.equip("tophat"); s.equip("roundglasses"); s.equip("bowtie"); s.equip("backpack"); s.hideInScenes = false
    s.save(to: d)
    check(d.string(forKey: "pengu.pref.outfit.head") == "tophat" && d.string(forKey: "pengu.pref.outfit.face") == "roundglasses"
          && d.string(forKey: "pengu.pref.outfit.neck") == "bowtie" && d.string(forKey: "pengu.pref.outfit.back") == "backpack", "key names")
    check(d.bool(forKey: "pengu.pref.outfit.hideInScenes") == false, "hide key")
    check(OutfitState.load(from: d) == s, "round trip")
    s.clear(.head); s.save(to: d)
    check(d.string(forKey: "pengu.pref.outfit.head") == "" && OutfitState.load(from: d).itemID(.head) == nil, "cleared slot saved as empty")
    // junk and misplaced ids are dropped
    d.set("scarf", forKey: "pengu.pref.outfit.head"); d.set("not-an-item", forKey: "pengu.pref.outfit.face"); d.set("backpack", forKey: "pengu.pref.outfit.neck")
    d.set("backpack", forKey: "pengu.pref.outfit.back")
    let l = OutfitState.load(from: d)
    check(l.itemID(.head) == nil && l.itemID(.face) == nil && l.itemID(.neck) == nil && l.itemID(.back) == "backpack", "bad ids dropped, only the right slot kept")
}

@MainActor func testScenes() {
    for (id, slot) in [("hat", OutfitSlot.head), ("cool", .face), ("cape", .neck)] {
        check(OutfitLogic.suppressedSlots(sceneID: id, hideInScenes: true) == [slot], "\(id) hides \(slot)")
        check(OutfitLogic.suppressedSlots(sceneID: id, hideInScenes: false).isEmpty, "\(id) keeps everything when hide is off")
    }
    for id in ["plane", "small", nil, "drag.held", "throw.fly"] as [String?] {
        check(OutfitLogic.suppressedSlots(sceneID: id, hideInScenes: true).isEmpty, "\(String(describing: id)) keeps all")
    }
    check(Set(OutfitLogic.sceneSlots.keys) == Set(FallDirector.all.map { $0.id }).subtracting(["plane"]), "rule table matches the fall scene ids")
    // fade: 0.2 s from fully shown to hidden and back
    var a = 1.0
    for _ in 0..<12 { a = OutfitLogic.fade(a, toward: 0, dt: 0.01) }
    check(abs(a - 0.4) < 1e-9, "fade at 0.12 s = 0.4, got \(a)")
    for _ in 0..<10 { a = OutfitLogic.fade(a, toward: 0, dt: 0.01) }
    check(a == 0, "hidden after 0.2 s")
    for _ in 0..<25 { a = OutfitLogic.fade(a, toward: 1, dt: 0.01) }
    check(a == 1, "restored in 0.2 s")
    check(OutfitLogic.beatPulse(phase: 0) == 1 && OutfitLogic.beatPulse(phase: 0.5) < OutfitLogic.beatPulse(phase: 0.2) && OutfitLogic.beatPulse(phase: 0.99) < 0.01 + 0.0067, "beat pulse decays")
}

@MainActor func testRandomAndReset() {
    var seen = Set<String>()
    for seed in 0..<400 {
        var g = Lcg(s: UInt64(seed) &* 7919 &+ 1)
        let r = OutfitState.random(rng: { g.next() })
        check(r.hasItems, "random is never empty (seed \(seed))")
        for (slot, id) in r.worn { check(OutfitLogic.item(id)?.slot == slot, "random item in the right slot"); seen.insert(id) }
    }
    check(seen.count == 10, "every item reachable by random: \(seen.count)")
    // forced empty roll still returns one item
    var z = Seq(vals: [0.99, 0.99, 0.99, 0.99, 0.5, 0.5])
    let one = OutfitState.random(rng: { z.next() })
    check(one.worn.count == 1, "all slots skipped -> one item forced")
    var all = Seq(vals: [0.0, 0.0])
    check(OutfitState.random(fill: 1, rng: { all.next() }).worn.count == 4, "fill 1 -> all four slots")
    check(OutfitState.random(hideInScenes: false, rng: { all.next() }).hideInScenes == false, "random keeps the hide switch")
}

struct Lcg { var s: UInt64
    mutating func next() -> Double { s = s &* 6364136223846793005 &+ 1442695040888963407; return Double(s >> 11) / Double(1 << 53) } }

@MainActor func testStore() {
    let d = freshDefaults()
    let store = OutfitStore(defaults: d)
    var posts = 0
    let tok = NotificationCenter.default.addObserver(forName: .penguOutfitChanged, object: nil, queue: nil) { _ in posts += 1 }
    store.equip("beanie"); store.equip("beanie")
    check(posts == 1, "no notification for a no-op, got \(posts)")
    store.toggle("beanie")
    check(!store.state.hasItems && posts == 2, "toggle takes it off")
    store.toggle("scarf"); store.toggle("sunglasses")
    check(store.state.wornItems.map(\.id) == ["sunglasses", "scarf"], "toggle puts on")
    store.setHideInScenes(false)
    check(OutfitStore(defaults: d).state == store.state, "a new store reads what was saved")
    store.randomise()
    check(store.state.hasItems && store.state.hideInScenes == false, "random keeps hide switch")
    store.reset()
    check(!store.state.hasItems && !OutfitStore(defaults: d).state.hasItems, "reset is saved")
    NotificationCenter.default.removeObserver(tok)
}

@MainActor func anchors(nod: Double = 0, tilt: Double = 0, t: Double = 0) -> PenguinAnchors {
    var a = PenguinAnchors()
    a.eyeLeft = CGPoint(x: 160, y: 266 + nod); a.eyeRight = CGPoint(x: 240, y: 266 + nod)
    a.crown = CGPoint(x: 200, y: 172 + nod); a.chest = CGPoint(x: 200, y: 346 + t)
    a.tilt = tilt
    return a
}

@MainActor func testOverlayEffect() {
    let fx = OutfitOverlayEffect()
    var changes = 0
    fx.onChange = { changes += 1 }
    check(!fx.isVisible && !fx.isFinished && !fx.isWorn, "empty: not worn, 2D overlay never needed, never finishes")
    var st = OutfitState(); st.equip("beanie"); st.equip("scarf"); st.equip("headphones")
    fx.apply(st)
    check(fx.isWorn && !fx.isVisible && changes == 1, "wearing: worn, announced, but no 2D overlay (items are 3D)")
    fx.apply(st)
    check(changes == 1, "same state: no change event")
    // the old 2D draw is gone: nothing is ever painted into the overlay
    let ctx0 = bitmap()
    fx.draw(ctx0, size: CGSize(width: 400, height: 480), anchors: PenguinAnchors(), layer: .front)
    fx.draw(ctx0, size: CGSize(width: 400, height: 480), anchors: PenguinAnchors(), layer: .behind)
    check(alphaSum(ctx0) == 0, "the overlay path draws no pixel")

    // wear list for the renderer: slot order, ids, full fade
    let w = fx.wearList()
    check(w == [OutfitWear(id: "headphones", fade: 1), OutfitWear(id: "scarf", fade: 1)], "wear list in slot order, headphones replaced the beanie: \(w)")

    // springs: a sudden drop of the head (landing) makes the pom lag, the tails swing, then everything settles
    var a = anchors()
    for _ in 0..<30 { fx.update(dt: 1.0 / 30, anchors: a) }
    var peakPom = 0.0, peakTail = 0.0
    for i in 0..<30 {
        a = anchors(nod: i < 2 ? 18 : 0, t: i < 2 ? 14 : 0)
        fx.update(dt: 1.0 / 30, anchors: a)
        let m = fx.motion
        peakPom = max(peakPom, Double(abs(m.pom.y))); peakTail = max(peakTail, Double(abs(m.tail)))
        check(m.pom.x.isFinite && m.pom.y.isFinite && m.tail.isFinite && m.tail2.isFinite && m.streamer.x.isFinite, "sway finite")
        check(Double(m.tail) >= OutfitOverlayEffect.tailRange.lowerBound - 1e-6 && Double(m.tail) <= OutfitOverlayEffect.tailRange.upperBound + 1e-6, "tail angle clamped")
    }
    check(peakPom > 0.01 && peakPom < 0.5, "pom sways a little after a sudden head move (peak \(peakPom) rad)")
    // a sideways shove of the body swings the tail visibly but within the clamp
    var b = anchors()
    var peakSide = 0.0
    for i in 0..<45 {
        b = anchors(); b.chest = CGPoint(x: 200 + (i < 6 ? Double(i) * 6 : 36), y: 346); b.crown = CGPoint(x: 200 + (i < 6 ? Double(i) * 6 : 36), y: 172)
        fx.update(dt: 1.0 / 30, anchors: b)
        peakSide = max(peakSide, Double(abs(fx.motion.tail)))
    }
    check(peakSide > 0.04 && peakSide <= 0.32 + 1e-6, "scarf tail swings after a shove, inside its clamp (peak \(peakSide) rad)")
    // settles to the small idle sway only
    for _ in 0..<200 { fx.update(dt: 1.0 / 30, anchors: b) }
    check(abs(fx.motion.pom.x) < 0.05 && abs(fx.motion.tail) < 0.08 && abs(fx.motion.tie) < 0.01, "motion settles to the idle sway")
    check(fx.motion.glow >= 0 && fx.motion.glow <= 1, "glow in range")
    OutfitOverlayEffect.beatPulseProvider = { 0.9 }
    fx.update(dt: 1.0 / 30, anchors: b)
    check(abs(Double(fx.motion.glow) - 0.9) < 1e-6, "glow follows the beat pulse provider")
    OutfitOverlayEffect.beatPulseProvider = nil

    // scene suppression fades the head slot in 0.2 s and brings it back
    fx.sceneID = "hat"
    var t = 0.0
    while t < 0.1 { fx.update(dt: 1.0 / 30, anchors: anchors()); t += 1.0 / 30 }
    check(fx.slotAlpha(.head) > 0 && fx.slotAlpha(.head) < 1, "head item fading (\(fx.slotAlpha(.head)))")
    let mid = fx.wearList().first { $0.id == "headphones" }
    check(mid != nil && mid!.fade > 0 && mid!.fade < 1, "renderer sees the partial fade")
    while t < 0.3 { fx.update(dt: 1.0 / 30, anchors: anchors()); t += 1.0 / 30 }
    check(fx.slotAlpha(.head) == 0 && fx.slotAlpha(.neck) == 1, "head hidden, neck stays")
    check(fx.wearList() == [OutfitWear(id: "scarf", fade: 1)], "hidden slot leaves the wear list")
    fx.sceneID = nil
    for _ in 0..<8 { fx.update(dt: 1.0 / 30, anchors: anchors()) }
    check(fx.slotAlpha(.head) == 1 && fx.wearList().count == 2, "head restored after the scene")
    st.hideInScenes = false; fx.apply(st); fx.sceneID = "hat"
    for _ in 0..<12 { fx.update(dt: 1.0 / 30, anchors: anchors()) }
    check(fx.slotAlpha(.head) == 1, "hide off: nothing hidden")
    // removing the item resets its fade
    var st2 = st; st2.clear(.head); fx.apply(st2)
    check(fx.slotAlpha(.head) == 1 && fx.wearList() == [OutfitWear(id: "scarf", fade: 1)], "cleared slot alpha resets")
    // nothing worn: update is a no-op and the wear list is empty
    let none = OutfitOverlayEffect()
    none.update(dt: 1.0 / 30, anchors: anchors())
    check(none.wearList().isEmpty, "nothing worn, empty wear list")
}

@MainActor func bitmap() -> CGContext {
    let c = CGContext(data: nil, width: 400, height: 480, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue)!
    c.translateBy(x: 0, y: 480); c.scaleBy(x: 1, y: -1)
    return c
}
@MainActor func alphaSum(_ c: CGContext) -> Int {
    guard let d = c.data else { return 0 }
    let p = d.bindMemory(to: UInt8.self, capacity: c.bytesPerRow * c.height)
    var s = 0
    for y in 0..<c.height { for x in 0..<c.width { s += Int(p[y * c.bytesPerRow + x * 4]) } }   // premultipliedFirst: byte 0 = alpha
    return s
}

@MainActor func testHostIntegration() {
    let host = EffectsHost()
    var changes = 0
    host.onChange = { changes += 1 }
    check(!host.isVisible && !host.isActive, "host idle: hidden")
    _ = host.advance(dt: 1.0 / 30)
    check(host.outfit.sceneID == nil, "nothing playing, nothing worn: no work")
    var st = OutfitState(); st.equip("sunglasses")
    host.outfit.apply(st)
    check(!host.isVisible && !host.isActive && changes == 1, "wearing does NOT show the 2D overlay (3D items); scene flag stays false")
    // a fall scene tells the outfit which scene plays
    let sc = PropellerHatScene()
    host.play(sc)
    _ = host.advance(dt: 1.0 / 30)
    check(host.outfit.sceneID == "hat" && host.isVisible, "scene id reaches the outfit; the scene shows the overlay")
    host.stop()
    check(!host.isVisible, "after the scene the overlay hides again")
    _ = host.advance(dt: 1.0 / 30)
    check(host.outfit.sceneID == nil, "scene id cleared")
    host.outfit.apply(OutfitState())
    check(!host.isVisible, "nothing worn, nothing playing: hidden")
}

@MainActor func testThumbnails() {
    // the wardrobe tiles still use the 2D vector art: every item draws a thumbnail
    for it in OutfitLogic.catalog {
        let t = bitmap()
        OutfitArt.drawThumbnail(t, id: it.id, size: CGSize(width: 148, height: 144))
        check(alphaSum(t) > 0, "\(it.id) thumbnail")
    }
}

// MARK: 3D meshes (pure geometry: no Metal)

@MainActor func testMeshes() {
    var totalTris = 0
    for id in OutfitLogic.catalog.map(\.id) {
        guard let m = OutfitMeshes.build(id) else { check(false, "\(id) builds"); continue }
        check(m.id == id && !m.parts.isEmpty, "\(id) has parts")
        totalTris += m.triangleCount
        check(m.triangleCount > 500 && m.triangleCount < 30000, "\(id) triangle budget: \(m.triangleCount)")
        var bad = 0, badN = 0, badIdx = 0
        for p in m.parts {
            check(p.mesh.idx.count % 3 == 0, "\(id) index count multiple of 3")
            for v in p.mesh.v {
                if !(v.pos.x.isFinite && v.pos.y.isFinite && v.pos.z.isFinite && v.normal.x.isFinite && v.normal.y.isFinite && v.normal.z.isFinite) { bad += 1 }
                if abs(simd_length(v.normal) - 1) > 0.02 { badN += 1 }
                if !(v.color2.w >= 0 && v.color2.w <= 1) { bad += 1 }
            }
            for i in p.mesh.idx where Int(i) >= p.mesh.v.count { badIdx += 1 }
            check(p.mesh.gpuFloats.count == p.mesh.v.count * OMesh.floatsPerVertex, "\(id) gpu layout")
        }
        check(bad == 0, "\(id): \(bad) non-finite values / skin weights outside 0...1")
        check(badN == 0, "\(id): \(badN) normals not unit length")
        check(badIdx == 0, "\(id): indices inside the vertex buffer")
        let b = m.bounds
        check(b.hi.y < 4.4 && b.lo.y > -0.1 && abs(b.hi.x) < 1.6 && abs(b.lo.x) < 1.6, "\(id) bounds inside the pet window: \(b)")
    }
    check(totalTris < 100000, "all items together stay small: \(totalTris) triangles")
    // slots / skinning: head and face items ride the head node (weight 1), the backpack bag the body (0), neck items blend
    func weights(_ id: String) -> (lo: Float, hi: Float) {
        var lo: Float = 1, hi: Float = 0
        for p in OutfitMeshes.build(id)!.parts { for v in p.mesh.v { lo = min(lo, v.color2.w); hi = max(hi, v.color2.w) } }
        return (lo, hi)
    }
    for id in ["beanie", "partyhat", "tophat", "headphones", "sunglasses", "roundglasses", "hairbow"] { let w = weights(id); check(w.lo == 1 && w.hi == 1, "\(id) follows the head node") }
    let bp = weights("backpack"); check(bp.lo == 0, "backpack follows the body")
    let sc = weights("scarf"); check(sc.lo >= 0 && sc.hi <= 1 && sc.hi > 0.5, "scarf blends body/head through the neck range: \(sc)")
    // head items sit above the neck; glasses in front of the eyes; hats above the eyes; backpack behind the body
    for id in ["beanie", "partyhat", "tophat"] { check(OutfitMeshes.build(id)!.bounds.lo.y > 1.2 && OutfitMeshes.build(id)!.bounds.hi.y > 3.0, "\(id) is a hat (crown above the head)") }
    for id in ["sunglasses", "roundglasses"] { let b = OutfitMeshes.build(id)!.bounds; check(b.hi.z > 1.1 && b.lo.y > 1.4 && b.hi.y < 2.4, "\(id) in front of the eyes: \(b)") }
    check(OutfitMeshes.build("backpack")!.bounds.lo.z < -1.2, "backpack sticks out behind the body")
    check(OutfitMeshes.build("headphones")!.bounds.hi.x > 1.25 && OutfitMeshes.build("headphones")!.bounds.lo.x < -1.25, "headphone cups sit beside the head")
    // parts: glass is its own pass, moving parts carry a sway group, headphone glow is flagged
    for id in ["sunglasses", "roundglasses"] { check(OutfitMeshes.build(id)!.parts.contains { $0.pass == .glass }, "\(id) has glass lenses") }
    check(!OutfitMeshes.build("beanie")!.parts.contains { $0.pass == .glass }, "beanie has no glass")
    let sw = Set(OutfitMeshes.build("scarf")!.parts.map(\.sway)); check(sw.contains(.tailA) && sw.contains(.tailB), "scarf tails sway")
    check(OutfitMeshes.build("beanie")!.parts.contains { $0.sway == .pom } && OutfitMeshes.build("partyhat")!.parts.contains { $0.sway == .streamer }, "pom / streamers sway")
    check(OutfitMeshes.build("headphones")!.parts.contains { $0.mesh.v.first?.params.y == 1 }, "headphone cup glow part is flagged")
    do { let b = OutfitMeshes.build("hairbow")!.bounds; check(b.lo.y > 2.0 && b.hi.y < 3.3 && b.hi.x - b.lo.x < 1.7, "hair bow is low and small: \(b)") }
    check(OutfitMeshes.build("nope") == nil, "unknown id")
    // sway matrices: identity at rest, the pivot never moves
    var m = OutfitSwayState()
    check(OutfitRenderer.swayMatrix(.pom, pivot: SIMD3(0, 3, 0), m) == matrix_identity_float4x4, "no sway = identity")
    m.pom = SIMD2(0.3, 0.1); m.tail = -0.2
    let piv = SIMD3<Float>(0.4, 1.2, 0.8)
    for s in [OSway.pom, .tailA] {
        let r = OutfitRenderer.swayMatrix(s, pivot: piv, m) * SIMD4(piv, 1)
        check(simd_length(SIMD3(r.x, r.y, r.z) - piv) < 1e-5, "\(s) pivot stays put")
    }
    let down = OutfitRenderer.swayMatrix(.tailA, pivot: piv, m) * SIMD4(piv + SIMD3(0, -1, 0), 1)
    check(down.x < piv.x - 0.15, "negative tail angle swings the hanging end toward -x: \(down)")
}

@MainActor func testMeshKit() {
    // body fit table: the head egg and the belly
    check(abs(Fit.halfWidth(1.85) - 1.01) < 0.03, "head half width \(Fit.halfWidth(1.85))")
    check(abs(Fit.front(0, 1.85) - 1.0) < 0.05 && abs(Fit.back(0, 1.85) + 0.83) < 0.06, "head depth \(Fit.front(0, 1.85)) \(Fit.back(0, 1.85))")
    check(Fit.front(0.5, 0.8) < Fit.front(0, 0.8), "belly curves away from the centre")
    let r = Fit.ring(2.0, pad: 0.1)
    check(abs(r.rx - 1.1) < 0.03 && r.rz > 0.9, "ring grown by the pad: \(r)")
    // surfaces: a sphere's normals point outward and its area is about 4 pi r^2
    let sph = MeshKit.ellipsoid(centre: SIMD3(1, 2, 3), radii: SIMD3(repeating: 0.5), segs: 32, rings: 20)
    var outward = 0
    for v in sph.v where simd_dot(v.normal, v.pos - SIMD3(1, 2, 3)) > 0 { outward += 1 }
    check(outward == sph.v.count, "sphere normals outward (\(outward)/\(sph.v.count))")
    var area: Float = 0
    for t in stride(from: 0, to: sph.idx.count, by: 3) {
        let a = sph.v[Int(sph.idx[t])].pos, b = sph.v[Int(sph.idx[t + 1])].pos, c = sph.v[Int(sph.idx[t + 2])].pos
        area += simd_length(simd_cross(b - a, c - a)) / 2
    }
    check(abs(area - 4 * .pi * 0.25) < 0.1, "sphere area \(area)")
    // winding agrees with the normals (counter-clockwise from outside)
    var agree = 0, total = 0
    for t in stride(from: 0, to: sph.idx.count, by: 3) {
        let a = sph.v[Int(sph.idx[t])], b = sph.v[Int(sph.idx[t + 1])], c = sph.v[Int(sph.idx[t + 2])]
        let n = simd_cross(b.pos - a.pos, c.pos - a.pos)
        if simd_length(n) > 1e-9 { total += 1; if simd_dot(n, a.normal) > 0 { agree += 1 } }
    }
    check(agree == total, "triangle winding agrees with the normals (\(agree)/\(total))")
    // lathe, superellipsoid and closed tubes are outward too (the shader trusts the winding for front / back lighting)
    func outwardFraction(_ m: OMesh, _ c: SIMD3<Float>) -> Float { Float(m.v.filter { simd_dot($0.normal, $0.pos - c) > 0 }.count) / Float(m.v.count) }
    let lathe = MeshKit.lathe([MeshKit.Ring(y: 0, rx: 1e-4, rz: 1e-4, cz: 0), MeshKit.Ring(y: 0.5, rx: 0.8, rz: 0.8, cz: 0), MeshKit.Ring(y: 1.2, rx: 0.5, rz: 0.5, cz: 0), MeshKit.Ring(y: 1.8, rx: 1e-4, rz: 1e-4, cz: 0)], segs: 32)
    check(outwardFraction(lathe, SIMD3(0, 0.9, 0)) > 0.98, "lathe normals outward: \(outwardFraction(lathe, SIMD3(0, 0.9, 0)))")
    let sup = MeshKit.superellipsoid(centre: SIMD3(0, 1, 0), half: SIMD3(0.8, 0.5, 0.3), exponent: 0.35)
    check(outwardFraction(sup, SIMD3(0, 1, 0)) > 0.98, "superellipsoid normals outward: \(outwardFraction(sup, SIMD3(0, 1, 0)))")
    let ringPath = (0..<24).map { i -> SIMD3<Float> in let a = Float(i) / 24 * 2 * .pi; return SIMD3(sin(a), 0, cos(a)) }
    let tor = MeshKit.tube(ringPath, closed: true, segs: 10, steps: 48, radius: { _ in SIMD2(0.1, 0.1) })
    var torOK = 0
    for v in tor.v { let c = SIMD3(v.pos.x, 0, v.pos.z); let cc = simd_normalize(c) ; if simd_dot(v.normal, v.pos - cc) > 0 { torOK += 1 } }
    check(torOK == tor.v.count, "closed tube normals outward (\(torOK)/\(tor.v.count))")
    // a tube is hollow around its path: every vertex is the section radius away from the path (straight tube along z)
    let tb = MeshKit.tube([SIMD3(0, 0, 0), SIMD3(0, 0, 1)], segs: 12, radius: { _ in SIMD2(0.1, 0.1) }, caps: true)
    var ok = true
    for v in tb.v where v.pos.z > 0.01 && v.pos.z < 0.99 { if abs(hypot(v.pos.x, v.pos.y) - 0.1) > 0.01 { ok = false } }
    check(ok, "tube radius")
    // catmull passes through its control points
    let pts: [SIMD3<Float>] = [SIMD3(0, 0, 0), SIMD3(1, 2, 0), SIMD3(3, 1, 1), SIMD3(4, 4, 2)]
    check(simd_length(catmull(pts, 0) - pts[0]) < 1e-5 && simd_length(catmull(pts, 1) - pts[3]) < 1e-5 && simd_length(catmull(pts, 1.0 / 3) - pts[1]) < 1e-4, "catmull interpolates")
}

@main
struct OutfitTestMain {
    @MainActor static func main() {
        testCatalogAndSlots(); testPersistence(); testScenes(); testRandomAndReset(); testStore(); testOverlayEffect(); testHostIntegration(); testThumbnails(); testMeshKit(); testMeshes()
        // leave no preference files behind (cfprefsd writes them asynchronously, so wait a moment first)
        Thread.sleep(forTimeInterval: 0.4)
        let prefs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Preferences")
        for n in suites { UserDefaults.standard.removePersistentDomain(forName: n); try? FileManager.default.removeItem(at: prefs.appendingPathComponent(n + ".plist")) }
        if failures == 0 { print("PASS: outfit tests") } else { print("FAILED: \(failures) checks"); exit(1) }
    }
}
