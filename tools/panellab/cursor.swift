import AppKit
// macOS arrow cursor (NSCursor.arrow image, black arrow with white outline) on transparent background, 3x.
// usage: cursor out.png
_ = NSApplication.shared
let img = NSCursor.arrow.image
print(img.size)
let w = max(1, Int(ceil(img.size.width))), h = max(1, Int(ceil(img.size.height)))
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w*3, pixelsHigh: h*3, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: w, height: h)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
NSGraphicsContext.current?.imageInterpolation = .high
img.draw(in: NSRect(x: 0, y: 0, width: w, height: h))
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
print("hotspot", NSCursor.arrow.hotSpot, "size", w, h, "reps", img.representations.map { "\($0.pixelsWide)x\($0.pixelsHigh)" })
