import AppKit

// Entry point. Menu-bar (agent) app: no Dock icon. The App/ folder is the app shell
// (status item, menu); the pet itself lives in Pet/ and Brain/.

@main
@MainActor
enum PenguMain {
    static func main() {
        if PanelSnapshot.renderAllIfRequested() { exit(0) }
        // One Pengu at a time: a second copy would fight the first over the hook socket and show two penguins.
        if let bundleId = Bundle.main.bundleIdentifier {
            let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleId)
                .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
            if let running = others.first {
                running.activate()
                exit(0)
            }
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
        _ = delegate
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusMenu: StatusMenuController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        PetController.shared.start()
        MusicWatcher.shared.start()   // dance to music: Music/Spotify notifications, optional audio check
        statusMenu = StatusMenuController()
        ShortcutManager.shared.start()   // SHORTCUTS: global hotkeys (Shortcuts/)
        HookInstaller.standard().refreshHelperCopyIfInstalled()
        // Agent watcher: hook socket -> router -> session store -> card; decisions go back through the server.
        SessionStore.shared.responder = HookServer.shared
        HookServer.shared.start(handler: AgentEventRouter.shared)
        UpdateNoticeController.shared.start()   // UPDATE: bubble above the pet when a new version is out
        UpdateChecker.shared.start()   // UPDATE: check shortly after launch, then about every 24 h (Update/)
        if PenguSettings.shared.openPanelAtLaunch { PanelWindowController.shared.show() }
    }

    /// Opening Pengu.app again (Finder, Spotlight) while it runs brings up the panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        PanelWindowController.shared.show()
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        HookServer.shared.stop()
    }
}
