import Foundation
import CoreGraphics
#if canImport(AppKit)
import AppKit
#endif

/// Which screen a Claude session lives on, found from its terminal window (pure matching; the window list comes from the OS).
/// Used so that each penguin reacts (finished / needs you) only to the sessions running on its own screen.
struct TerminalWindow: Equatable, Sendable {
    var ownerBundleId: String?
    var title: String
    var frame: CGRect
}

enum SessionScreenLogic {
    /// Lowercased letters and digits only ("Daily Reports" -> "dailyreports"), so "Daily Report", "daily-reports" and "MO · Daily Report" compare.
    static func normalise(_ s: String) -> String {
        String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(Character.init))
    }

    /// True when a window title mentions the project: the whole name, or its first word of 4+ letters ("pengu-app" ~ "ME · Pengu").
    static func titleMatches(_ title: String, project: String) -> Bool {
        let t = normalise(title), p = normalise(project)
        guard p.count >= 3, !t.isEmpty else { return false }
        if t.contains(p) { return true }
        let first = project.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).first.map { normalise(String($0)) } ?? ""
        return first.count >= 4 && t.contains(first)
    }

    /// The frame of the terminal window that belongs to the session: a title that names the project wins; otherwise, when the
    /// session's app has windows on one screen only (`screenOf` gives the same value for all of them), that window.
    static func frame(windows: [TerminalWindow], bundleId: String?, project: String, cwdBase: String?,
                      screenOf: (CGRect) -> Int?) -> CGRect? {
        let own = windows.filter { w in bundleId == nil || w.ownerBundleId == bundleId }
        let names = [project] + (cwdBase.map { [$0] } ?? [])
        let hits = own.filter { w in names.contains { titleMatches(w.title, project: $0) } }
        if let first = hits.first {
            // several matching windows on different screens: ambiguous
            let screens = Set(hits.compactMap { screenOf($0.frame) })
            return screens.count <= 1 ? first.frame : nil
        }
        let screens = Set(own.compactMap { screenOf($0.frame) })
        if screens.count == 1, let f = own.first?.frame { return f }
        return nil
    }

    /// The display (by `screenOf` index) with the largest overlap with `rect`.
    static func bestScreen(for rect: CGRect, screens: [CGRect]) -> Int? {
        var best: (Int, CGFloat)?
        for (i, s) in screens.enumerated() {
            let r = s.intersection(rect)
            let a = r.isNull ? 0 : r.width * r.height
            if a > (best?.1 ?? 0) { best = (i, a) }
        }
        return best?.0
    }
}

#if canImport(AppKit)
@MainActor
enum SessionScreens {
    /// The display id of the screen the session's terminal window is on; nil when unknown (then every penguin reacts, as before).
    static func displayID(for s: AgentSession) -> CGDirectDisplayID? {
        let ids = NSScreen.screens.compactMap { $0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID }
        let bounds = ids.map { CGDisplayBounds($0) }
        // iTerm2 / Terminal.app know their window bounds by session / tty (no Screen Recording permission needed).
        if let r = scriptedWindowBounds(host: s.host), let i = SessionScreenLogic.bestScreen(for: r, screens: bounds) { return ids[i] }
        let infos = (CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]) ?? []
        var bundleByPid: [pid_t: String] = [:]
        for a in NSWorkspace.shared.runningApplications { if let b = a.bundleIdentifier { bundleByPid[a.processIdentifier] = b } }
        var windows: [TerminalWindow] = []
        for i in infos {
            guard (i[kCGWindowLayer as String] as? Int) == 0,
                  let pid = i[kCGWindowOwnerPID as String] as? Int32,
                  let b = i[kCGWindowBounds as String] as? [String: CGFloat],
                  let w = b["Width"], let h = b["Height"], w > 200, h > 120 else { continue }
            windows.append(TerminalWindow(ownerBundleId: bundleByPid[pid], title: (i[kCGWindowName as String] as? String) ?? "",
                                          frame: CGRect(x: b["X"] ?? 0, y: b["Y"] ?? 0, width: w, height: h)))
        }
        let bundle = TerminalTarget.resolveBundleId(bundleId: s.host.bundleId, termProgram: s.host.termProgram)
        let screenOf: (CGRect) -> Int? = { SessionScreenLogic.bestScreen(for: $0, screens: bounds) }
        let base = URL(fileURLWithPath: s.cwd).lastPathComponent
        guard let f = SessionScreenLogic.frame(windows: windows, bundleId: bundle, project: s.project, cwdBase: base, screenOf: screenOf),
              let idx = screenOf(f) else { return nil }
        return ids[idx]
    }

    /// Window bounds (top-left origin, like CGDisplayBounds) of the session's window via AppleScript; nil if unknown.
    private static func scriptedWindowBounds(host: SessionHost) -> CGRect? {
        func safe(_ x: String) -> String? {
            let ok = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_:/.")
            return !x.isEmpty && x.unicodeScalars.allSatisfy(ok.contains) ? x : nil
        }
        var src: String?
        let running = Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        if let sid = host.itermSessionId, running.contains("com.googlecode.iterm2"),
           let g = safe(sid.split(separator: ":").last.map(String.init) ?? sid) {
            src = """
            tell application "iTerm2"
              repeat with w in windows
                repeat with t in tabs of w
                  repeat with s in sessions of t
                    if unique id of s is "\(g)" then return bounds of w
                  end repeat
                end repeat
              end repeat
            end tell
            """
        } else if let tty = host.tty, running.contains("com.apple.Terminal"), let t = safe(tty) {
            src = """
            tell application "Terminal"
              repeat with w in windows
                repeat with tb in tabs of w
                  if tty of tb is "\(t)" then return bounds of w
                end repeat
              end repeat
            end tell
            """
        }
        guard let src else { return nil }
        var err: NSDictionary?
        guard let d = NSAppleScript(source: src)?.executeAndReturnError(&err), d.numberOfItems == 4 else { return nil }
        let v = (1...4).map { CGFloat(d.atIndex($0)?.int32Value ?? 0) }
        return CGRect(x: v[0], y: v[1], width: v[2] - v[0], height: v[3] - v[1])
    }
}
#endif
