import Foundation

/// Display names of the couple (defaults "Him" / "Her"), stored in UserDefaults. Pure helper: the UI lives elsewhere.
enum CoupleNames {
    static let keyHim = "pengu.couple.nameHim"
    static let keyHer = "pengu.couple.nameHer"
    static let defaultHim = "Him"
    static let defaultHer = "Her"
    static let maxLength = 20

    static func him(_ d: UserDefaults = .standard) -> String { name(d, keyHim, defaultHim) }
    static func her(_ d: UserDefaults = .standard) -> String { name(d, keyHer, defaultHer) }

    static func setHim(_ s: String, _ d: UserDefaults = .standard) { d.set(clean(s) ?? defaultHim, forKey: keyHim) }
    static func setHer(_ s: String, _ d: UserDefaults = .standard) { d.set(clean(s) ?? defaultHer, forKey: keyHer) }

    /// Trimmed, single-line, at most `maxLength` characters; nil when empty.
    static func clean(_ s: String) -> String? {
        let t = s.components(separatedBy: .newlines).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? nil : String(t.prefix(maxLength))
    }

    private static func name(_ d: UserDefaults, _ key: String, _ fallback: String) -> String {
        d.string(forKey: key).flatMap(clean) ?? fallback
    }
}
