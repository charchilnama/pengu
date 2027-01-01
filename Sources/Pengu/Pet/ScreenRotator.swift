import AppKit

/// Reads and sets a display's rotation (the same switch as System Settings > Displays > Rotation). macOS has no public
/// API for this, so it uses the private MonitorPanel framework; every call fails quietly when that is unavailable.
@MainActor
enum ScreenRotator {
    static let angles = [0, 90, 180, 270]

    private static func display(_ id: CGDirectDisplayID) -> NSObject? {
        dlopen("/System/Library/PrivateFrameworks/MonitorPanel.framework/MonitorPanel", RTLD_NOW)
        guard let cls = NSClassFromString("MPDisplayMgr") as? NSObject.Type,
              let all = cls.init().value(forKey: "displays") as? [NSObject] else { return nil }
        return all.first { ($0.value(forKey: "displayID") as? NSNumber)?.uint32Value == id }
    }

    static func canRotate(_ id: CGDirectDisplayID) -> Bool {
        guard let d = display(id), d.responds(to: NSSelectorFromString("setOrientation:")) else { return false }
        return (d.value(forKey: "canChangeOrientation") as? NSNumber)?.boolValue ?? false
    }

    static func angle(_ id: CGDirectDisplayID) -> Int { Int(CGDisplayRotation(id).rounded()) }

    static func set(_ degrees: Int, on id: CGDirectDisplayID) {
        guard angles.contains(degrees), angle(id) != degrees, canRotate(id) else { return }
        display(id)?.setValue(degrees, forKey: "orientation")
    }
}
