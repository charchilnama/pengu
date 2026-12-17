import CoreGraphics
import simd

/// Window size, camera and the penguin's landmarks inside the pet window.
/// Pure (no AppKit) so the controller can use it and tests can check it.
enum PetGeometry {
    /// Pet window size in points. Taller than wide: the penguin is about 1.3x taller than wide,
    /// plus room above the head for hops and squash.
    static let panelSize = CGSize(width: 200, height: 240)
    /// The original 140x180 window: the penguin keeps its size, the extra room above and beside it is for props and particles.
    static let referenceHeight: CGFloat = 180

    /// Camera: slightly above, looking at the body centre, framed so the penguin fills ~80 % of the height.
    static let cameraTarget = SIMD3<Float>(0, 2.09, 0)
    static let cameraDistance: Float = 9.867
    static let cameraElevation: Float = 0.45
    static let fovY: Float = 30

    static var aspect: Float { Float(panelSize.width / panelSize.height) }

    static func camera(aspect: Float = PetGeometry.aspect) -> (viewProj: float4x4, eye: SIMD3<Float>) {
        let eye = SIMD3<Float>(cameraTarget.x, cameraTarget.y + cameraElevation, cameraTarget.z + cameraDistance)
        let proj = perspective(fovyDeg: fovY, aspect: aspect, near: 0.1, far: 100)
        return (proj * lookAt(eye: eye, target: cameraTarget), eye)
    }

    /// Projects a model-space point (penguin at rest, root at the origin) to window points
    /// (origin bottom-left, y up, like AppKit).
    static func project(_ p: SIMD3<Float>) -> CGPoint {
        let c = camera().viewProj * SIMD4(p, 1)
        let ndc = SIMD2(c.x / c.w, c.y / c.w)
        return CGPoint(x: CGFloat((ndc.x + 1) / 2) * panelSize.width,
                       y: CGFloat((ndc.y + 1) / 2) * panelSize.height)
    }

    /// Where the feet touch the ground, in window points from the bottom-left.
    static let feetPoint: CGPoint = project(SIMD3(0, 0, 0.25))
    /// Head centre (between the eyes), in window points.
    static let headPoint: CGPoint = project(SIMD3(0, 1.75, 0.6))
    /// Top of the head, in window points (for cards and bubbles above the pet).
    static let headTop: CGPoint = project(SIMD3(0, 2.62, 0))

    /// Body hit area: an ellipse covering the body and head (window points). Units measured on the model:
    /// body ~ 2.0 wide, 2.6 tall from the feet.
    static let bodyRect: CGRect = {
        let left = project(SIMD3(-1.0, 1.2, 0)).x
        let right = project(SIMD3(1.0, 1.2, 0)).x
        let bottom = project(SIMD3(0, 0.05, 0.4)).y
        let top = headTop.y
        return CGRect(x: left, y: bottom, width: right - left, height: top - bottom)
    }()

    /// Extra hit areas (design window points) for the worn head item: hats stick out above the body ellipse, and clicks
    /// there used to fall through to the window behind (the hat could not be grabbed). Set by `setHeadgear`.
    nonisolated(unsafe) static var headgearRects: [CGRect] = []

    /// Model-space boxes (x min, x max, y min, y max) that cover each head item, generous on purpose.
    /// Measured on the real meshes with tools/outfitlab/lab3d (`./lab3d union <id>`) over the front view, 3/4 view,
    /// head roll +-0.12 and nod 0.2, in 14-pt slabs padded by 1 pt; Tests/test-hitareas.sh checks every measured
    /// point. The party hat's tip leans to +x (screen right); the headphones' cups are separate side boxes.
    private static let headgearBoxes: [String: [(Float, Float, Float, Float)]] = [
        "beanie": [
            (-1.26, 1.26, 1.80, 2.16),
            (-1.21, 1.21, 2.11, 2.46),
            (-1.07, 1.07, 2.42, 2.77),
            (-0.76, 0.76, 2.73, 3.08),
            (-0.60, 0.60, 3.04, 3.38),
            (-0.43, 0.43, 3.34, 3.52),
        ],
        "partyhat": [
            (-0.70, 0.69, 2.55, 2.90),
            (-0.55, 0.69, 2.86, 3.21),
            (-0.39, 0.69, 3.17, 3.52),
            (-0.24, 0.74, 3.47, 3.82),
            (-0.09, 0.75, 3.78, 4.04),
        ],
        "tophat": [
            (-1.28, 1.29, 2.51, 2.86),
            (-1.03, 1.11, 2.82, 3.17),
            (-0.86, 0.80, 3.12, 3.47),
            (-0.85, 0.79, 3.43, 3.73),
        ],
        "headphones": [
            (-1.46, -0.69, 1.23, 1.58),
            (0.90, 1.46, 1.23, 1.58),
            (-1.46, -0.66, 1.54, 1.89),
            (0.93, 1.46, 1.54, 1.89),
            (-1.45, -0.65, 1.85, 2.20),
            (0.90, 1.45, 1.85, 2.20),
            (-1.28, -0.72, 2.16, 2.51),
            (0.76, 1.28, 2.16, 2.51),
            (-1.06, -0.24, 2.46, 2.82),
            (0.29, 1.06, 2.46, 2.82),
            (-0.70, 0.68, 2.77, 3.12),
        ],
        // the hair bow sits low on the top-right of the head (screen right), so two small boxes are enough
        "hairbow": [
            (0.30, 1.55, 1.95, 2.30),
            (0.05, 1.50, 2.25, 2.70),
            (-0.50, 1.30, 2.65, 3.20),
        ],
    ]

    /// Call when the worn head item changes (nil = none).
    static func setHeadgear(_ id: String?) {
        guard let id, let boxes = headgearBoxes[id] else { headgearRects = []; return }
        headgearRects = boxes.map { b in
            let a = project(SIMD3(b.0, b.2, 0)), c = project(SIMD3(b.1, b.3, 0))
            return CGRect(x: min(a.x, c.x), y: min(a.y, c.y), width: abs(c.x - a.x), height: abs(c.y - a.y))
        }
    }

    /// True when a point in window coordinates (bottom-left origin) is on the penguin.
    static func isOverBody(_ p: CGPoint) -> Bool {
        let r = bodyRect
        let dx = (p.x - r.midX) / (r.width / 2)
        let dy = (p.y - r.midY) / (r.height / 2)
        if dx * dx + dy * dy <= 1 { return true }
        return headgearRects.contains { $0.contains(p) }
    }

    // MARK: Window scale (pet size setting)
    // Everything above is in DESIGN points (the 200x240 window): the brain, the effects scenes and the panel's own
    // preview stage work in this space. The real pet window is `scale` times bigger; the controller uses these.

    /// Pet size factor (1 = 100 %). Set on the main thread by the controller.
    nonisolated(unsafe) static var scale: CGFloat = 1

    static var windowSize: CGSize { CGSize(width: panelSize.width * scale, height: panelSize.height * scale) }
    static var windowFeet: CGPoint { CGPoint(x: feetPoint.x * scale, y: feetPoint.y * scale) }
    static var windowHead: CGPoint { CGPoint(x: headPoint.x * scale, y: headPoint.y * scale) }
    static var windowHeadTop: CGPoint { CGPoint(x: headTop.x * scale, y: headTop.y * scale) }
    static var windowBodyRect: CGRect {
        CGRect(x: bodyRect.minX * scale, y: bodyRect.minY * scale, width: bodyRect.width * scale, height: bodyRect.height * scale)
    }

    /// Hit test for a point in real window coordinates (bottom-left origin) at the current scale.
    static func isOverWindowBody(_ p: CGPoint) -> Bool {
        isOverBody(CGPoint(x: p.x / scale, y: p.y / scale))
    }
}
