import AppKit

/// Menu-bar status item and its short menu. Everything else lives in the Pengu panel (UI/Panel).
@MainActor
final class StatusMenuController: NSObject, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private let menu = NSMenu()
    private let panelItem = NSMenuItem()
    private let showItem = NSMenuItem()
    private let sleepItem = NSMenuItem()
    private let agentsItem = NSMenuItem()
    private let chatItem = NSMenuItem()
    private let recapItem = NSMenuItem()   // Recap
    private let updateItem = NSMenuItem()   // UPDATE
    private let releaseItem = NSMenuItem()
    private let releaseSeparator = NSMenuItem.separator()
    private let turnItem = NSMenuItem()
    private let throwItem = NSMenuItem()

    override init() {
        super.init()
        if let button = statusItem.button {
            let image = NSImage(named: "MenuBarIcon")
            image?.isTemplate = true
            image?.size = NSSize(width: 18, height: 18)
            button.image = image
            button.toolTip = "Pengu"
        }

        panelItem.title = "Open Pengu Panel…"; panelItem.action = #selector(openPanel); panelItem.keyEquivalent = ","
        showItem.action = #selector(toggleVisible)
        sleepItem.action = #selector(toggleSleep)
        agentsItem.title = "Show Agents"; agentsItem.action = #selector(showAgents)
        chatItem.title = "Chat with Pengu…"; chatItem.action = #selector(openChat)
        recapItem.title = "Today's Recap"; recapItem.action = #selector(openRecap)
        updateItem.title = "Check for Updates…"; updateItem.action = #selector(checkForUpdates)   // UPDATE
        releaseItem.title = "Release Waiting Requests"; releaseItem.action = #selector(releasePending)
        let quit = NSMenuItem(title: "Quit Pengu", action: #selector(quit), keyEquivalent: "q")

        for item in [panelItem, showItem, sleepItem, agentsItem, chatItem, recapItem, updateItem, releaseItem, quit] { item.target = self }
        menu.items = [panelItem, .separator(), showItem, sleepItem, turnItem, throwItem, .separator(), agentsItem, chatItem, recapItem, updateItem, releaseItem, releaseSeparator, quit]
        menu.delegate = self
        statusItem.menu = menu
        refresh()
    }

    func menuNeedsUpdate(_ menu: NSMenu) { refresh() }

    private func refresh() {
        let pet = PetController.shared
        showItem.title = pet.isVisible ? "Hide Pengu" : "Show Pengu"
        sleepItem.title = pet.isSleeping ? "Wake Pengu" : "Put Pengu to Sleep"
        sleepItem.isEnabled = pet.isVisible
        chatItem.isHidden = !ChatPrefs.chatEnabled()
        recapItem.isHidden = !RecapPrefs.enabled()
        // UPDATE: name the new version in the menu once one is known.
        if case .available(let m) = UpdateChecker.shared.status { updateItem.title = "Update to \(m.version)…" }
        else { updateItem.title = "Check for Updates…" }
        refreshTurnMenu()
        throwItem.title = "Throw Something!"
        throwItem.action = #selector(throwSomething); throwItem.target = self
        throwItem.isHidden = !pet.isCoupled
        // SHORTCUTS: show the recorded keys on the menu items (display only; Shortcuts/ShortcutManager.swift).
        let sc = ShortcutManager.shared
        sc.decorate(panelItem, .openPanel, fallback: ","); sc.decorate(showItem, .toggleVisible); sc.decorate(chatItem, .openChat)
        // "Release Waiting Requests" only appears while something is waiting.
        let store = SessionStore.shared
        let waiting = !store.pendingPermissions.isEmpty || !store.pendingQuestions.isEmpty
        releaseItem.isHidden = !waiting
        releaseSeparator.isHidden = !waiting
    }

    /// "Turn Screen": one submenu per display that macOS can rotate.
    private func refreshTurnMenu() {
        turnItem.title = "Turn Screen"
        let sub = NSMenu()
        let names = [0: "Normal", 90: "90°", 180: "Upside down (180°)", 270: "270°"]
        for screen in NSScreen.screens {
            guard let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value,
                  ScreenRotator.canRotate(id) else { continue }
            let angles = NSMenu()
            for degrees in ScreenRotator.angles {
                let item = NSMenuItem(title: names[degrees] ?? "\(degrees)°", action: #selector(turnScreen(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = [Int(id), degrees]
                item.state = ScreenRotator.angle(id) == degrees ? .on : .off
                angles.addItem(item)
            }
            let parent = NSMenuItem(title: screen.localizedName, action: nil, keyEquivalent: "")
            parent.submenu = angles
            sub.addItem(parent)
        }
        turnItem.submenu = sub
        turnItem.isHidden = sub.items.isEmpty
    }

    @objc private func turnScreen(_ sender: NSMenuItem) {
        guard let v = sender.representedObject as? [Int], v.count == 2 else { return }
        CoupleDirector.shared.turnScreen(CGDirectDisplayID(v[0]), to: v[1])
    }

    @objc private func throwSomething() { CoupleDirector.shared.throwNow() }

    @objc private func openPanel() { PanelWindowController.shared.show() }

    @objc private func toggleVisible() {
        let pet = PetController.shared
        pet.setVisible(!pet.isVisible)
    }

    @objc private func toggleSleep() {
        let pet = PetController.shared
        if pet.isSleeping { pet.wakeUp() } else { pet.sleepNow() }
    }

    @objc private func openChat() { ChatCardController.shared.toggle() }

    // UPDATE: opens the About page (Updates group) and runs a manual check.
    @objc private func checkForUpdates() {
        PanelWindowController.shared.show(page: .about)
        UpdateChecker.shared.checkNow()
    }

    @objc private func openRecap() { RecapCardController.shared.showFromMenu() }

    @objc private func showAgents() { AgentCardController.shared.show(reason: .manual) }

    /// Escape hatch: if a card ever can't be answered, this hands every waiting request back to Claude Code's own prompt.
    @objc private func releasePending() {
        let store = SessionStore.shared
        for r in store.pendingPermissions { store.replyInTerminal(r.id) }
        for q in store.pendingQuestions { store.replyInTerminal(q.id) }
        AgentCardController.shared.hide()
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
