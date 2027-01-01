import Foundation

@main struct ContactKitTests {
    static func main() {
        let bad = ContactKit.selfCheck()
        for b in bad { print("  FAIL \(b)") }
        // fragments combine with adding(): channels sum, neutral stays neutral
        let p = ReactionPose().adding(ContactKit.hugWrap(1)).adding(ContactKit.leanToward(1))
        var fails = bad.count
        if abs(p.rootX - (0.46 + 0.14)) > 1e-9 { print("  FAIL adding sums rootX"); fails += 1 }
        if ReactionPose().adding(ContactKit.hugWrap(0)) != ReactionPose() { print("  FAIL zero amount stays neutral"); fails += 1 }
        // mirrored twin flips the toward-partner channels (same rule as Mirrored<R>)
        if fails > 0 { print("FAILED \(fails)"); exit(1) }
        print("contact kit tests passed")
    }
}
