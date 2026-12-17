import AppKit
import SwiftUI

/// A second, live penguin inside the panel (its own renderer and brain) so reactions can be watched and played with
/// right there: click it to poke it, move the mouse and it follows with its eyes, try walk / sit / sleep.
@MainActor
final class PenguinStage: ObservableObject {
    static let shared = PenguinStage()
    /// Couple preview penguins carry a role (bow tie / hair bow / pink fur); the shared stage has none.
    let role: CoupleRole?
    init(role: CoupleRole? = nil) { self.role = role }

    private(set) var view: PetView?
    private var stack: PetStack?
    private var brain: PenguinBrain?
    private var motion = PetMotion()

    @Published var sleeping = false { didSet { apply() ; brain?.handle(sleeping ? .fellAsleep : .wokeUp) } }
    @Published var walking = false { didSet { apply() } }
    @Published var sitting = false { didSet { apply() } }
    @Published var facingRight = true { didSet { apply() } }
    /// Wardrobe preview: the penguin slowly turns on a turntable so every side of the outfit can be seen (drag to turn it
    /// by hand; the turntable resumes a moment after letting go). Off on the Reactions page.
    @Published var turntable = true { didSet { applyTurntable() } }
    /// Wardrobe preview wanted by the page on screen (turntable switch on/off is the user's; this just enables the mode).
    private(set) var previewMode = false

    /// Creates the view the first time it is needed (loads the model once).
    func makeView() -> NSView {
        if view == nil, let v = PetView.make() {
            let b = PenguinBrain(renderer: v.renderer)
            b.automaticReactions = false   // the preview penguin never reacts to real agents or the clock
            v.brain = b
            let st = PetStack(petView: v)
            if let role { st.setRole(role) }
            b.effects = st.host
            brain = b
            view = v
            stack = st
            apply()
            applyTurntable()
        }
        return stack ?? NSView()
    }

    /// Turns the wardrobe preview mode on / off (the Wardrobe section calls this when it appears / disappears).
    func setPreviewMode(_ on: Bool, autoRotate: Bool? = nil) {
        previewMode = on
        if let a = autoRotate { turntable = a }
        if !on { view?.previewYaw = 0; view?.turntableSpeed = 0 } else { applyTurntable() }
    }

    private func applyTurntable() {
        view?.turntableSpeed = previewMode && turntable ? 0.55 : 0
        if !turntable && previewMode { /* keep the current angle: the user parked it */ }
    }

    /// Dragging the preview turns the penguin by hand (dx in points).
    func dragYaw(dx: CGFloat) {
        guard previewMode else { return }
        view?.previewYaw += Float(dx) * 0.012
        view?.holdTurntable(for: 2.0)
    }

    func resetYaw() { view?.previewYaw = 0 }

    func play(_ name: String) {
        if sleeping { sleeping = false }
        brain?.handle(.react(name))
    }

    func poke() {
        if sleeping { sleeping = false } else { brain?.handle(.poke) }
    }

    /// Pointer position inside the stage (SwiftUI coordinates, y down), size of the stage in points.
    func pointer(at p: CGPoint?, in size: CGSize) {
        guard let p, size.width > 0 else { motion.cursorOffset = CGVector(dx: 0, dy: 0); apply(); return }
        // The pet window is 140x180 pt; the stage shows the same picture larger.
        let scale = size.width / PetGeometry.panelSize.width
        let head = PetGeometry.headPoint
        motion.cursorOffset = CGVector(dx: (p.x / scale) - head.x, dy: ((size.height - p.y) / scale) - head.y)
        apply()
    }

    private func apply() {
        motion.sleeping = sleeping
        motion.walking = walking && !sleeping
        motion.speed = motion.walking ? 45 : 0
        motion.direction = facingRight ? 1 : -1
        motion.sitting = sitting && !sleeping && !walking
        view?.motion = motion
    }

    /// Frees the model and GPU memory when the panel closes.
    func release() {
        view?.brain = nil
        brain?.effects = nil
        stack?.removeFromSuperview()
        stack = nil
        view = nil
        brain = nil
        sleeping = false; walking = false; sitting = false
    }
}

/// Hosts the shared stage view. One NSView (the stage's PetStack) can live in only one place, and SwiftUI may build several
/// representables for it at once (ViewThatFits builds BOTH of its alternatives, the Reactions page has its own): whichever
/// grabbed it last used to win and the visible one stayed blank (no window = the Metal view pauses). This container takes the
/// stage only while it is actually in a window, so the visible copy always shows the penguin.
final class StageHostView: NSView {
    let stage: PenguinStage
    init(stage: PenguinStage) {
        self.stage = stage
        super.init(frame: .zero)
        wantsLayer = true
    }
    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("not used") }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        attach()
    }

    /// Moves the stage view in here when this container is on screen.
    func attach() {
        guard window != nil else { return }
        let s = MainActor.assumeIsolated { stage.makeView() }
        if s.superview !== self {
            s.removeFromSuperview()
            s.frame = bounds
            addSubview(s)
        }
    }

    override func layout() {
        super.layout()
        for v in subviews { v.frame = bounds }
    }
}

struct PenguinStageView: NSViewRepresentable {
    @ObservedObject var stage: PenguinStage
    func makeNSView(context: Context) -> StageHostView { StageHostView(stage: stage) }
    func updateNSView(_ nsView: StageHostView, context: Context) { nsView.attach() }
}
