import Foundation

/// Which couple scenes the user switched off in the panel's scene gallery (all on by default). Pure; the director filters with it.
enum CoupleSceneSettings {
    static let key = "pengu.couple.disabledScenes"

    static func disabled(_ d: UserDefaults = .standard) -> Set<String> {
        Set(d.stringArray(forKey: key) ?? [])
    }
    static func isEnabled(_ id: String, _ d: UserDefaults = .standard) -> Bool { !disabled(d).contains(id) }
    static func setEnabled(_ id: String, _ on: Bool, _ d: UserDefaults = .standard) {
        var s = disabled(d)
        if on { s.remove(id) } else { s.insert(id) }
        d.set(s.sorted(), forKey: key)
    }
    static func setAll(enabled: Bool, ids: [String], _ d: UserDefaults = .standard) {
        var s = disabled(d)
        for id in ids { if enabled { s.remove(id) } else { s.insert(id) } }
        d.set(s.sorted(), forKey: key)
    }
    /// Scenes the director may pick (greetings stay on always).
    static func pool(_ all: [CoupleEpisode], _ d: UserDefaults = .standard) -> [CoupleEpisode] {
        let off = disabled(d)
        return all.filter { $0.kind == .greeting || !off.contains($0.id) }
    }
}
