// Portions adapted from Coucou (MIT, © Louis Raillé) — see THIRD_PARTY_NOTICES.md.
import Foundation
#if canImport(AppKit)
import AppKit
#endif

/// Picks which app "jump to terminal" should bring to the front. Foundation-only logic.
enum TerminalTarget {
    /// Tried in order when the session's own app is unknown or not running.
    static let knownTerminals = [
        "com.apple.Terminal", "com.googlecode.iterm2", "net.kovidgoyal.kitty",
        "com.mitchellh.ghostty", "com.cmuxterm.app", "dev.warp.Warp-Stable",
        "com.github.wez.wezterm", "org.alacritty",
    ]

    /// TERM_PROGRAM (lowercased) -> bundle id, for hooks that run without __CFBundleIdentifier.
    static let termPrograms: [String: String] = [
        "warpterminal":   "dev.warp.Warp-Stable",
        "apple_terminal": "com.apple.Terminal",
        "iterm.app":      "com.googlecode.iterm2",
        "ghostty":        "com.mitchellh.ghostty",
        "kitty":          "net.kovidgoyal.kitty",
        "alacritty":      "org.alacritty",
        "wezterm":        "com.github.wez.wezterm",
        "hyper":          "co.zeit.hyper",
        "zed":            "dev.zed.Zed",
        "vscode":         "com.microsoft.VSCode",
    ]

    /// Display names for known hosts (any other bundle id is still accepted as a host).
    static let names: [String: String] = [
        "dev.warp.Warp-Stable": "Warp", "dev.warp.Warp-Preview": "Warp",
        "com.apple.Terminal": "Terminal", "com.googlecode.iterm2": "iTerm",
        "com.mitchellh.ghostty": "Ghostty", "net.kovidgoyal.kitty": "kitty",
        "org.alacritty": "Alacritty", "com.github.wez.wezterm": "WezTerm",
        "co.zeit.hyper": "Hyper", "dev.zed.Zed": "Zed", "com.cmuxterm.app": "cmux",
        "com.stablyai.orca": "Orca", "com.microsoft.VSCode": "VS Code",
        "com.microsoft.VSCodeInsiders": "VS Code Insiders",
        "com.todesktop.230313mzl4w4u92": "Cursor", "com.exafunction.windsurf": "Windsurf",
    ]

    /// The host app's bundle id: explicit bundle id first, else derived from TERM_PROGRAM.
    static func resolveBundleId(bundleId: String?, termProgram: String?) -> String? {
        let own = bundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !own.isEmpty { return own }
        if let tp = termProgram?.lowercased(), let id = termPrograms[tp] { return id }
        return nil
    }

    static func hostName(bundleId: String?) -> String? {
        bundleId.flatMap { names[$0] }
    }

    /// Bundle ids to try, in order: the session's app, then the known terminals.
    static func candidates(sessionBundleId: String?) -> [String] {
        let own = sessionBundleId?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !own.isEmpty else { return knownTerminals }
        return [own] + knownTerminals.filter { $0 != own }
    }

    /// First candidate that is currently running, or nil.
    static func pick(sessionBundleId: String?, running: Set<String>) -> String? {
        candidates(sessionBundleId: sessionBundleId).first { running.contains($0) }
    }
}

#if canImport(AppKit)
enum TerminalJump {
    /// Brings the session's host app forward (iTerm / Terminal.app: also focuses the session/tab).
    /// Returns false when nothing could be activated.
    @MainActor @discardableResult
    static func jump(to host: SessionHost) -> Bool {
        let id = TerminalTarget.resolveBundleId(bundleId: host.bundleId, termProgram: host.termProgram)
        let apps = NSWorkspace.shared.runningApplications
        let running = Set(apps.compactMap(\.bundleIdentifier))
        guard let pick = TerminalTarget.pick(sessionBundleId: id, running: running),
              let app = apps.first(where: { $0.bundleIdentifier == pick }) else {
            // Not running: relaunch the session's own host if we know it.
            if let id, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) {
                NSWorkspace.shared.openApplication(at: url, configuration: .init(), completionHandler: nil)
                return true
            }
            return false
        }
        if pick == "com.googlecode.iterm2", let sid = host.itermSessionId { focusITerm(sessionId: sid) }
        else if pick == "com.apple.Terminal", let tty = host.tty { focusTerminalApp(tty: tty) }
        return app.activate()
    }

    private static func safe(_ s: String) -> String? {
        let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_:/.")
        return !s.isEmpty && s.unicodeScalars.allSatisfy(ok.contains) ? s : nil
    }

    /// ITERM_SESSION_ID looks like "w0t0p0:GUID"; the GUID is the session's `unique id`.
    private static func focusITerm(sessionId: String) {
        let guid = sessionId.split(separator: ":").last.map(String.init) ?? sessionId
        guard let g = safe(guid) else { return }
        run("""
        tell application "iTerm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if unique id of s is "\(g)" then
                  select w
                  select t
                  select s
                  return
                end if
              end repeat
            end repeat
          end repeat
        end tell
        """)
    }

    private static func focusTerminalApp(tty: String) {
        guard let t = safe(tty) else { return }
        run("""
        tell application "Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(t)" then
                set selected of t to true
                set index of w to 1
                return
              end if
            end repeat
          end repeat
        end tell
        """)
    }

    private static func run(_ source: String) {
        var err: NSDictionary?
        NSAppleScript(source: source)?.executeAndReturnError(&err)
    }
}
#endif
