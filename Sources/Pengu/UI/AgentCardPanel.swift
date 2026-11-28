import AppKit
import SwiftUI

extension Notification.Name { static let penguCardUserDrag = Notification.Name("pengu.cardUserDrag") }

final class AgentCardPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    // Manual window drag: press anywhere on the card and move more than a few points and the card follows the
    // mouse; a plain click (no movement) goes to the buttons as usual. Done at the window level because dragging
    // via SwiftUI background views never reached the card in the real app.
    private var downScreen: NSPoint?
    private var downOrigin: NSPoint = .zero
    private var isDragging = false
    private static let dragThreshold: CGFloat = 4

    private func screenPoint(_ event: NSEvent) -> NSPoint {
        NSPoint(x: frame.origin.x + event.locationInWindow.x, y: frame.origin.y + event.locationInWindow.y)
    }

    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            // A click anywhere on the card makes it key first, so the very first click reaches the buttons.
            if !isKeyWindow { makeKey() }
            downScreen = screenPoint(event)
            downOrigin = frame.origin
            isDragging = false
        case .leftMouseDragged:
            guard let start = downScreen else { break }
            let now = screenPoint(event)
            if !isDragging {
                guard hypot(now.x - start.x, now.y - start.y) >= Self.dragThreshold else { break }
                isDragging = true
                NotificationCenter.default.post(name: .penguCardUserDrag, object: nil)
                // Cancel the press in the content (release far outside every control) so no button fires after the drag.
                if let cancel = NSEvent.mouseEvent(with: .leftMouseUp, location: NSPoint(x: -10_000, y: -10_000),
                                                   modifierFlags: [], timestamp: event.timestamp, windowNumber: windowNumber,
                                                   context: nil, eventNumber: event.eventNumber, clickCount: 1, pressure: 0) {
                    super.sendEvent(cancel)
                }
            }
            setFrameOrigin(NSPoint(x: downOrigin.x + (now.x - start.x), y: downOrigin.y + (now.y - start.y)))
            return          // the content never sees the drag
        case .leftMouseUp:
            let wasDragging = isDragging
            downScreen = nil
            isDragging = false
            if wasDragging { return }
        default:
            break
        }
        super.sendEvent(event)
    }
}

/// Hosting view that accepts the click that also activates the window.
final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
