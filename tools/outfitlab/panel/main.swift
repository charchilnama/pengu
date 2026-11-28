import AppKit
import SwiftUI

// Renders the Wardrobe section (OutfitSection.swift, the real file) to a PNG with stand-ins for the panel group and the
// live stage (the stage shows a picture rendered by the lab). Offscreen only.
@main
struct PanelLab {
    @MainActor static func main() {
        OutfitStore.shared.equip("beanie"); OutfitStore.shared.equip("roundglasses"); OutfitStore.shared.equip("scarf")
        let view = OutfitSection().padding(22).frame(width: 560).background(Color(nsColor: .windowBackgroundColor))
        let r = ImageRenderer(content: view)
        r.scale = 2
        guard let cg = r.cgImage else { print("render failed"); return }
        let url = URL(fileURLWithPath: CommandLine.arguments[1])
        let d = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(d, cg, nil); CGImageDestinationFinalize(d)
        print("ok", cg.width, cg.height)
    }
}
