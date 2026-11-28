import AppKit
import SwiftUI

enum OverlayLayer { case behind, front }

struct PanelGroup<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(14).frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.primary.opacity(0.05)))
    }
}

@MainActor final class PenguinStage: ObservableObject { static let shared = PenguinStage() }
struct PenguinStageView: View {
    @ObservedObject var stage: PenguinStage
    var body: some View {
        if let im = NSImage(contentsOfFile: CommandLine.arguments[2]) { Image(nsImage: im).resizable().scaledToFit() } else { Color.gray }
    }
}
