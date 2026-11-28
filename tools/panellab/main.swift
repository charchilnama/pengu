import AppKit
import SwiftUI

// Wardrobe section (the real OutfitSection.swift) with partyhat + sunglasses + scarf worn, 3x. Offscreen only.
// Uses the lab's own UserDefaults domain (not Pengu's). usage: panellab out.png
@main
struct PanelLab {
    @MainActor static func main() {
        let s = OutfitStore.shared
        s.reset(); s.equip("partyhat"); s.equip("sunglasses"); s.equip("scarf")
        let view = OutfitSection().padding(22).frame(width: 980)
            .background(Color.white).environment(\.colorScheme, .light)
        let hv = NSHostingView(rootView: view)
        let win = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 980, height: 900), styleMask: [.borderless], backing: .buffered, defer: false)
        win.appearance = NSAppearance(named: .aqua)
        win.contentView = hv; win.alphaValue = 0.01; win.orderFrontRegardless()
        for _ in 0..<2 {
            for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
            win.setContentSize(NSSize(width: 980, height: ceil(hv.fittingSize.height)))
        }
        for _ in 0..<12 { RunLoop.current.run(until: Date().addingTimeInterval(0.05)) }
        hv.layoutSubtreeIfNeeded()
        let bd = hv.bounds
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bd.width) * 3, pixelsHigh: Int(bd.height) * 3, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = bd.size
        hv.cacheDisplay(in: bd, to: rep)
        try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
        let cg = rep.cgImage!
        print("ok", cg.width, cg.height)
    }
}
