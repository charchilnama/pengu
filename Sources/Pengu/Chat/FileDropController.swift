import AppKit

/// Dropping files or folders onto the pet attaches their paths to the chat input (text only; contents are never read).
///
/// The pet window is click-through (`ignoresMouseEvents = true`; PetController handles clicks and drags with event
/// monitors), so it can never be a drag destination on its own. This controller watches for a file drag that is
/// carried over the pet (global mouse-dragged monitor + the drag pasteboard), and only for that moment turns mouse
/// events on for the window so the overlay view below can accept the drop. Normal clicks and pet drags never see a
/// file on the drag pasteboard, so they are untouched. Mouse events go back off when the drag ends or leaves.
@MainActor
final class FileDropController {
    static let shared = FileDropController()
    private init() {}

    /// Extra room around the pet window (pt) in which a file drag arms the drop.
    private static let armMargin: CGFloat = 12

    private weak var panel: NSPanel?
    private var overlay: DropOverlayView?
    private var monitors: [Any] = []
    private var lastChangeCount = NSPasteboard(name: .drag).changeCount
    private var dragHasFiles = false
    private var armed = false
    private var safetyTimer: Timer?

    /// The overlay while a file drag is armed over the pet, else nil (the pet stays click-through).
    var dropTarget: NSView? { armed ? overlay : nil }

    func attach(to petPanel: NSPanel) {
        guard panel == nil, let content = petPanel.contentView else { return }
        panel = petPanel
        let o = DropOverlayView(frame: content.bounds)
        o.autoresizingMask = [.width, .height]
        o.onDrop = { [weak self] paths in self?.dropped(paths) }
        o.onEnd = { [weak self] in self?.disarm() }
        content.addSubview(o)
        overlay = o
        let mask: NSEvent.EventTypeMask = [.leftMouseDragged, .leftMouseUp]
        if let g = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { [weak self] e in
            let t = e.type
            MainActor.assumeIsolated { self?.mouse(t) }
        }) { monitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: mask, handler: { [weak self] e in
            let t = e.type
            MainActor.assumeIsolated { self?.mouse(t) }
            return e
        }) { monitors.append(l) }
    }

    private func mouse(_ type: NSEvent.EventType) {
        guard let panel else { return }
        if type == .leftMouseUp { disarm(); dragHasFiles = false; return }
        guard ChatPrefs.chatEnabled() else { return }
        // A new drag session bumps the drag pasteboard's change count; check once per drag what it carries.
        let pb = NSPasteboard(name: .drag)
        if pb.changeCount != lastChangeCount {
            lastChangeCount = pb.changeCount
            dragHasFiles = pb.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])
        }
        guard dragHasFiles, panel.isVisible else { return }
        let near = panel.frame.insetBy(dx: -Self.armMargin, dy: -Self.armMargin).contains(NSEvent.mouseLocation)
        if near { arm() } else { disarm() }
    }

    private func arm() {
        guard !armed, let panel else { return }
        armed = true
        panel.ignoresMouseEvents = false
        overlay?.registerForDraggedTypes([.fileURL])
        // Safety net: if the mouse-up was missed, give the window back to the click-through state.
        let t = Timer(timeInterval: 0.4, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.armed else { return }
                if NSEvent.pressedMouseButtons & 1 == 0 { self.disarm() }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        safetyTimer = t
    }

    private func disarm() {
        overlay?.setTargeted(false)
        guard armed else { return }
        armed = false
        safetyTimer?.invalidate(); safetyTimer = nil
        overlay?.unregisterDraggedTypes()
        panel?.ignoresMouseEvents = true
    }

    private func dropped(_ paths: [String]) {
        guard ChatPrefs.chatEnabled(), !paths.isEmpty else { return }
        ChatModel.shared.addAttachments(paths)
        ChatCardController.shared.show()
        PetController.shared.playReaction(named: "love")
    }
}

/// Transparent view over the pet that accepts file drops. It draws a dashed outline while a file is over it.
final class DropOverlayView: NSView {
    var onDrop: (([String]) -> Void)?
    var onEnd: (() -> Void)?
    private var targeted = false

    @MainActor func setTargeted(_ on: Bool) {
        guard targeted != on else { return }
        targeted = on
        needsDisplay = true
    }

    private func paths(_ info: NSDraggingInfo) -> [String] {
        let urls = info.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        return urls.map(\.path)
    }

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard !paths(sender).isEmpty else { return [] }
        MainActor.assumeIsolated { setTargeted(true) }
        return .copy
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { .copy }
    override func draggingExited(_ sender: NSDraggingInfo?) { MainActor.assumeIsolated { setTargeted(false) } }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { true }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        let p = paths(sender)
        guard !p.isEmpty else { return false }
        MainActor.assumeIsolated { setTargeted(false) }
        onDrop?(p)
        return true
    }
    override func concludeDragOperation(_ sender: NSDraggingInfo?) { onEnd?() }
    override func draggingEnded(_ sender: NSDraggingInfo) { onEnd?() }

    override func draw(_ dirtyRect: NSRect) {
        guard targeted else { return }
        let r = bounds.insetBy(dx: 6, dy: 6)
        let path = NSBezierPath(roundedRect: r, xRadius: 18, yRadius: 18)
        NSColor.controlAccentColor.withAlphaComponent(0.10).setFill()
        path.fill()
        NSColor.controlAccentColor.withAlphaComponent(0.9).setStroke()
        path.lineWidth = 2
        path.setLineDash([6, 4], count: 2, phase: 0)
        path.stroke()
    }
}
