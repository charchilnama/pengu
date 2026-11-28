import Combine
import Foundation

extension Notification.Name {
    /// Posted (main thread) after the worn outfit or the hide-in-scenes switch changed.
    static let penguOutfitChanged = Notification.Name("pengu.outfitChanged")
}

/// The saved outfit (pengu.pref.outfit.*), shared by the wardrobe panel and every pet overlay. Every change is saved and
/// announced with `.penguOutfitChanged`; overlays pick it up live (no restart).
@MainActor
final class OutfitStore: ObservableObject {
    static let shared = OutfitStore()

    @Published private(set) var state: OutfitState
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        state = OutfitState.load(from: defaults)
        PetGeometry.setHeadgear(state.itemID(.head))
    }

    func equip(_ id: String) { update { $0.equip(id) } }
    func clear(_ slot: OutfitSlot) { update { $0.clear(slot) } }
    func setHideInScenes(_ on: Bool) { update { $0.hideInScenes = on } }
    func reset() { update { $0.reset() } }
    func randomise() {
        let hide = state.hideInScenes
        var next = OutfitState.random(hideInScenes: hide, rng: { Double.random(in: 0..<1) })
        // a different outfit than the current one when possible
        for _ in 0..<5 where next == state { next = OutfitState.random(hideInScenes: hide, rng: { Double.random(in: 0..<1) }) }
        update { $0 = next }
    }

    /// Toggles an item: wears it, or takes it off when it is already worn.
    func toggle(_ id: String) {
        guard let it = OutfitLogic.item(id) else { return }
        if state.worn[it.slot] == id { clear(it.slot) } else { equip(id) }
    }

    private func update(_ change: (inout OutfitState) -> Void) {
        var s = state
        change(&s)
        guard s != state else { return }
        state = s
        PetGeometry.setHeadgear(s.itemID(.head))
        s.save(to: defaults)
        NotificationCenter.default.post(name: .penguOutfitChanged, object: nil)
    }
}
