import AppKit
import ImageIO
import UniformTypeIdentifiers

/// The sprite atlas as the Mac renderer draws it (8 x 14 cells), for Windows. The PNG holds the PREMULTIPLIED bytes
/// as they are (declared straight alpha so the encoder leaves them alone), which is what SpriteAtlasFile expects.
func exportAtlas(to url: URL) {
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    let img = SpriteAtlas.makeImage()
    let w = img.width, h = img.height
    var bytes = [UInt8](repeating: 0, count: w * h * 4)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    bytes.withUnsafeMutableBytes { buf in
        let ctx = CGContext(data: buf.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
    }
    guard let provider = CGDataProvider(data: Data(bytes) as CFData),
          let raw = CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: w * 4, space: space,
                            bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue), provider: provider,
                            decode: nil, shouldInterpolate: false, intent: .defaultIntent),
          let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)
    else { fail("cannot build the atlas image") }
    CGImageDestinationAddImage(dest, raw, nil)
    if !CGImageDestinationFinalize(dest) { fail("cannot write \(url.path)") }
}
