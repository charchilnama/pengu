import AppKit
import SwiftUI

enum OverlayLayer { case behind, front }

// Stand-ins for the panel group (same code as PanelRoot.swift) and the live Metal stage (blank offscreen).
struct PanelGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}
@MainActor final class PenguinStage: ObservableObject {
    static let shared = PenguinStage()
    @Published var turntable = true
    func setPreviewMode(_ on: Bool, autoRotate: Bool? = nil) {}
    func dragYaw(dx: CGFloat) {}
}
struct PenguinStageView: View { @ObservedObject var stage: PenguinStage; var body: some View { Color.clear } }
enum PetGeometry { static func setHeadgear(_ id: String?) {} }
