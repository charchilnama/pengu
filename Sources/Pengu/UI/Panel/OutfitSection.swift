import AppKit
import SwiftUI

/// Wardrobe on the Pet page: four rows (Head, Face, Neck, Back) of selectable tiles with a "None" tile first, an orange ring
/// on what is worn, Random / Reset buttons, the "Hide outfit during reactions" switch, and a live preview on the panel's
/// own penguin (PenguinStage). Every change is saved and applied to the desktop pet at once (OutfitStore -> PetStack).
struct OutfitSection: View {
    @ObservedObject private var store = OutfitStore.shared
    @ObservedObject private var stage = PenguinStage.shared
    @State private var lastDragX: CGFloat = 0

    private static let accent = Color(red: 1.0, green: 0.655, blue: 0.149)   // #FFA726, Pengu's orange
    private static let previewSize = CGSize(width: 240, height: 288)           // the pet window's 5:6 ratio

    var body: some View {
        PanelGroup {
            HStack {
                Label("Wardrobe", systemImage: "tshirt").font(.system(size: 13, weight: .semibold))
                Spacer()
                Button("Random outfit") { store.randomise() }
                Button("Reset outfit") { store.reset() }.disabled(!store.state.hasItems)
            }
            // Preview beside the rows when the panel is wide enough, under them when it is narrow.
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .top, spacing: 18) { rows; preview }
                VStack(alignment: .leading, spacing: 12) { rows; preview.frame(maxWidth: .infinity) }
            }
            Toggle("Hide outfit during reactions", isOn: Binding(get: { store.state.hideInScenes }, set: { store.setHideInScenes($0) }))
            Text("Reactions that bring their own prop swap the matching item for a moment (the propeller hat replaces the hat, Cool drop the glasses, the cape the scarf or bow tie) and put it back afterwards. Turn this off to keep everything on.")
                .font(.system(size: 11.5)).foregroundStyle(.tertiary)
        }
        .onAppear { stage.setPreviewMode(true) }
        .onDisappear { stage.setPreviewMode(false) }
    }

    private var rows: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(OutfitSlot.allCases, id: \.self) { slot in slotRow(slot) }
        }
    }

    private var preview: some View {
        VStack(spacing: 6) {
            PenguinStageView(stage: stage)
                .frame(width: Self.previewSize.width, height: Self.previewSize.height)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(LinearGradient(colors: [Color(red: 0.74, green: 0.83, blue: 0.95), Color(red: 0.97, green: 0.86, blue: 0.80)], startPoint: .topLeading, endPoint: .bottomTrailing)))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 2)
                    .onChanged { v in stage.dragYaw(dx: v.translation.width - lastDragX); lastDragX = v.translation.width }
                    .onEnded { _ in lastDragX = 0 })
            HStack(spacing: 8) {
                Text("Live preview").font(.system(size: 11)).foregroundStyle(.secondary)
                Toggle("Turn", isOn: $stage.turntable).toggleStyle(.switch).controlSize(.mini).font(.system(size: 11)).foregroundStyle(.secondary)
                    .help("Slowly turns Pengu around so you can see every side. Drag the preview to turn it by hand.")
            }
        }
    }

    private func slotRow(_ slot: OutfitSlot) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(slot.title.uppercased()).font(.system(size: 10.5, weight: .semibold)).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                tile(title: "None", selected: store.state.itemID(slot) == nil, id: nil) { store.clear(slot) }
                ForEach(OutfitLogic.items(in: slot)) { item in
                    tile(title: item.name, selected: store.state.itemID(slot) == item.id, id: item.id) { store.equip(item.id) }
                }
            }
        }
    }

    private func tile(title: String, selected: Bool, id: String?, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.92))
                    if let id {
                        Image(nsImage: OutfitThumbnails.image(id)).resizable().interpolation(.high).clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    } else {
                        Image(systemName: "nosign").font(.system(size: 22, weight: .regular)).foregroundStyle(.secondary.opacity(0.7))
                    }
                }
                .frame(width: 74, height: 72)
                Text(title).font(.system(size: 10.5)).lineLimit(1).foregroundStyle(.primary.opacity(0.85))
            }
            .padding(4)
            .frame(width: 84)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.primary.opacity(0.04)))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(selected ? Self.accent : Color.primary.opacity(0.12), lineWidth: selected ? 2.5 : 1))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// Wardrobe tile pictures, drawn from the same art code as the pet (OutfitArt) on a small stand-in penguin, cached.
@MainActor
enum OutfitThumbnails {
    private static var cache: [String: NSImage] = [:]
    private static let size = CGSize(width: 148, height: 144)   // 2x of the 74 x 72 pt tile

    static func image(_ id: String) -> NSImage {
        if let i = cache[id] { return i }
        let img = NSImage(size: size, flipped: true) { _ in
            guard let g = NSGraphicsContext.current?.cgContext else { return false }
            OutfitArt.drawThumbnail(g, id: id, size: size)
            return true
        }
        cache[id] = img
        return img
    }
}
