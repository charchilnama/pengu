import Foundation
import CoreGraphics

@main
struct SessionScreenTests {
    static var fails = 0
    static func check(_ ok: Bool, _ m: String) { if !ok { fails += 1; print("FAIL:", m) } }
    static func main() {
        let L = CGRect(x: 0, y: 0, width: 1400, height: 900), R = CGRect(x: 1400, y: 0, width: 1400, height: 900)
        let screens = [L, R]
        let of: (CGRect) -> Int? = { SessionScreenLogic.bestScreen(for: $0, screens: screens) }
        let w1 = TerminalWindow(ownerBundleId: "t", title: "ME · Pengu", frame: CGRect(x: 100, y: 50, width: 1000, height: 700))
        let w2 = TerminalWindow(ownerBundleId: "t", title: "MO · Daily Report (claude)", frame: CGRect(x: 1500, y: 50, width: 1000, height: 700))
        check(SessionScreenLogic.titleMatches("MO · Daily Report (claude)", project: "Daily Reports"), "daily reports")
        check(SessionScreenLogic.titleMatches("ME · Pengu", project: "pengu-app"), "pengu-app")
        check(!SessionScreenLogic.titleMatches("MO · Daily Report", project: "pengu-app"), "no cross match")
        check(!SessionScreenLogic.titleMatches("x", project: "ab"), "short never")
        let f1 = SessionScreenLogic.frame(windows: [w1, w2], bundleId: "t", project: "pengu-app", cwdBase: "pengu-app", screenOf: of)
        check(f1 == w1.frame, "pengu session -> left window")
        let f2 = SessionScreenLogic.frame(windows: [w1, w2], bundleId: "t", project: "Daily Reports", cwdBase: nil, screenOf: of)
        check(f2 == w2.frame && of(f2!) == 1, "daily reports session -> right screen")
        let untitled = [TerminalWindow(ownerBundleId: "t", title: "", frame: w1.frame), TerminalWindow(ownerBundleId: "t", title: "", frame: w2.frame)]
        check(SessionScreenLogic.frame(windows: untitled, bundleId: "t", project: "pengu-app", cwdBase: nil, screenOf: of) == nil, "no titles on two screens: unknown")
        check(SessionScreenLogic.frame(windows: [untitled[0]], bundleId: "t", project: "pengu-app", cwdBase: nil, screenOf: of) == w1.frame, "no titles, one screen: that screen")
        check(SessionScreenLogic.frame(windows: [w1], bundleId: "other", project: "pengu-app", cwdBase: nil, screenOf: of) == nil, "other app: unknown")
        print(fails == 0 ? "PASS session screen" : "FAILED \(fails)")
        exit(fails == 0 ? 0 : 1)
    }
}
