import Foundation

// Outfits (wardrobe): pure rules, no AppKit. Four slots, one item per slot, persistence, per-scene suppression, random
// outfit, reset. The drawing lives in OutfitItems.swift, the live overlay in OutfitOverlayEffect.swift.
// Tests: Tests/test-outfit.sh.

enum OutfitSlot: String, CaseIterable, Codable, Sendable {
    case head, face, neck, back
    var title: String { rawValue.capitalized }
}

struct OutfitItem: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let slot: OutfitSlot
    /// Overlay layers the item draws into: `.behind` = under the 3D penguin (backpack body, scarf back loop).
    let layers: Set<OverlayLayer>
}

enum OutfitLogic {
    /// The v1 catalog (10 items). Headphones share the head slot with the hats (they do not fit together).
    static let catalog: [OutfitItem] = [
        OutfitItem(id: "beanie", name: "Beanie", slot: .head, layers: [.front]),
        OutfitItem(id: "partyhat", name: "Party hat", slot: .head, layers: [.front]),
        OutfitItem(id: "tophat", name: "Top hat", slot: .head, layers: [.front]),
        OutfitItem(id: "headphones", name: "Headphones", slot: .head, layers: [.front]),
        OutfitItem(id: "hairbow", name: "Hair bow", slot: .head, layers: [.front]),
        OutfitItem(id: "sunglasses", name: "Sunglasses", slot: .face, layers: [.front]),
        OutfitItem(id: "roundglasses", name: "Round glasses", slot: .face, layers: [.front]),
        OutfitItem(id: "scarf", name: "Scarf", slot: .neck, layers: [.behind, .front]),
        OutfitItem(id: "bowtie", name: "Bow tie", slot: .neck, layers: [.front]),
        OutfitItem(id: "backpack", name: "Backpack", slot: .back, layers: [.behind, .front]),
    ]

    static func item(_ id: String) -> OutfitItem? { catalog.first { $0.id == id } }
    static func items(in slot: OutfitSlot) -> [OutfitItem] { catalog.filter { $0.slot == slot } }

    // MARK: persistence keys
    static func key(_ slot: OutfitSlot) -> String { "pengu.pref.outfit." + slot.rawValue }
    static let hideKey = "pengu.pref.outfit.hideInScenes"

    // MARK: scenes
    /// Scene id (FallScene.id) -> the slot whose item the scene's own prop replaces. Everything else stays worn
    /// (rescue plane keeps all, small drop and the drag / throw scenes keep all).
    static let sceneSlots: [String: OutfitSlot] = ["hat": .head, "cool": .face, "cape": .neck]

    /// Slots to hide while `sceneID` plays (empty when nothing plays or the user turned hiding off).
    static func suppressedSlots(sceneID: String?, hideInScenes: Bool) -> Set<OutfitSlot> {
        guard hideInScenes, let id = sceneID, let s = sceneSlots[id] else { return [] }
        return [s]
    }

    // MARK: motion helpers
    /// Fade time of a slot hiding / returning (s).
    static let fadeTime = 0.2

    /// Moves `alpha` toward `target` (0 or 1) at 1 / fadeTime per second.
    static func fade(_ alpha: Double, toward target: Double, dt: Double) -> Double {
        let step = dt / fadeTime
        return alpha < target ? min(target, alpha + step) : max(target, alpha - step)
    }

    /// Headphone cup glow from the beat phase (0 = on the beat, 0..<1): a peak on the beat that decays.
    static func beatPulse(phase: Double) -> Double { exp(-max(0, min(1, phase)) * 5) }
}

/// What is worn. At most one item per slot.
struct OutfitState: Equatable, Sendable {
    var worn: [OutfitSlot: String] = [:]
    /// Hide the slot a reaction scene replaces (propeller hat, cool drop sunglasses, hero cape) while it plays.
    var hideInScenes = true

    var hasItems: Bool { !worn.isEmpty }
    func itemID(_ slot: OutfitSlot) -> String? { worn[slot] }
    /// Worn items in slot order (head, face, neck, back).
    var wornItems: [OutfitItem] { OutfitSlot.allCases.compactMap { s in worn[s].flatMap(OutfitLogic.item) } }
    func isWearing(_ id: String) -> Bool { worn.values.contains(id) }

    /// Puts `id` on, replacing whatever is in its slot. Unknown ids are ignored (returns false).
    @discardableResult
    mutating func equip(_ id: String) -> Bool {
        guard let it = OutfitLogic.item(id) else { return false }
        worn[it.slot] = id
        return true
    }
    mutating func clear(_ slot: OutfitSlot) { worn[slot] = nil }
    /// Takes everything off (the hide-in-scenes preference stays).
    mutating func reset() { worn = [:] }

    /// A random outfit: each slot is filled with probability `fill` (random item); never empty. `rng` returns 0..<1.
    static func random(fill: Double = 0.65, hideInScenes: Bool = true, rng: () -> Double) -> OutfitState {
        var s = OutfitState(worn: [:], hideInScenes: hideInScenes)
        for slot in OutfitSlot.allCases where rng() < fill {
            let list = OutfitLogic.items(in: slot)
            s.worn[slot] = list[min(list.count - 1, Int(rng() * Double(list.count)))].id
        }
        if s.worn.isEmpty {
            let slot = OutfitSlot.allCases[min(3, Int(rng() * 4))]
            let list = OutfitLogic.items(in: slot)
            s.worn[slot] = list[min(list.count - 1, Int(rng() * Double(list.count)))].id
        }
        return s
    }

    // MARK: persistence (UserDefaults)
    func save(to d: UserDefaults) {
        for slot in OutfitSlot.allCases { d.set(worn[slot] ?? "", forKey: OutfitLogic.key(slot)) }
        d.set(hideInScenes, forKey: OutfitLogic.hideKey)
    }

    /// Reads the saved outfit. Unknown ids and ids stored under the wrong slot are dropped; hideInScenes defaults to true.
    static func load(from d: UserDefaults) -> OutfitState {
        var s = OutfitState()
        for slot in OutfitSlot.allCases {
            if let id = d.string(forKey: OutfitLogic.key(slot)), let it = OutfitLogic.item(id), it.slot == slot { s.worn[slot] = id }
        }
        s.hideInScenes = d.object(forKey: OutfitLogic.hideKey) as? Bool ?? true
        return s
    }
}
