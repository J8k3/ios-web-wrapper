// Renders an SVG to a square PNG with no color surprises (sRGB).
//   swift scripts/render-svg.swift in.svg out.png <size> [opaque]
// "opaque" drops the alpha channel, which App Store icons must not have.
import AppKit

let arguments = CommandLine.arguments
guard arguments.count >= 4, let size = Int(arguments[3]), let image = NSImage(contentsOfFile: arguments[1]) else {
    fatalError("usage: render-svg.swift in.svg out.png <size> [opaque]")
}
let alpha: CGImageAlphaInfo = arguments.contains("opaque") ? .noneSkipLast : .premultipliedLast
let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: alpha.rawValue)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
image.draw(in: NSRect(x: 0, y: 0, width: size, height: size))
let png = NSBitmapImageRep(cgImage: context.makeImage()!).representation(using: .png, properties: [:])!
try png.write(to: URL(fileURLWithPath: arguments[2]))
