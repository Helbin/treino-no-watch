import AppKit
import CoreGraphics

// Usage: icon <logo-reduced-light.png> <out.png> [gray]
let args = CommandLine.arguments
let size = 1024
let gray = args.count > 3 && args[3] == "gray"
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
func color(_ r: Int, _ g: Int, _ b: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(colorSpace: space, components: [CGFloat(r) / 255, CGFloat(g) / 255, CGFloat(b) / 255, a])!
}
// Background: the dark of the SportOS mark, with a faint lift toward the top.
let gradient = CGGradient(colorsSpace: space, colors: [color(6, 8, 13), color(13, 27, 42)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: CGFloat(size), y: CGFloat(size)), options: [])

// The SportOS mark.
let logo = NSImage(contentsOfFile: args[1])!.cgImage(forProposedRect: nil, context: nil, hints: nil)!
let logoWidth: CGFloat = 800
let logoHeight = logoWidth * CGFloat(logo.height) / CGFloat(logo.width)
let logoY: CGFloat = 512 // from the bottom (CoreGraphics origin)
ctx.interpolationQuality = .high
ctx.draw(logo, in: CGRect(x: (CGFloat(size) - logoWidth) / 2, y: logoY, width: logoWidth, height: logoHeight))

// Training: three rising bars, slanted like the mark.
let lime = color(192, 244, 63)
let barWidth: CGFloat = 92, gap: CGFloat = 44, base: CGFloat = 232
let heights: [CGFloat] = [96, 156, 216]
let total = barWidth * 3 + gap * 2
ctx.saveGState()
// Same lean as the letters of the logo (about 20 degrees).
ctx.concatenate(CGAffineTransform(a: 1, b: 0, c: 0.36, d: 1, tx: -0.36 * (base + 100), ty: 0))
for (i, h) in heights.enumerated() {
    let x = (CGFloat(size) - total) / 2 + CGFloat(i) * (barWidth + gap)
    let path = CGPath(roundedRect: CGRect(x: x, y: base, width: barWidth, height: h), cornerWidth: 22, cornerHeight: 22, transform: nil)
    ctx.addPath(path)
    ctx.setFillColor(lime)
    ctx.fillPath()
}
ctx.restoreGState()

var image = ctx.makeImage()!
if gray {
    let g = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
    g.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    let flat = g.makeImage()!
    let back = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                         bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    back.draw(flat, in: CGRect(x: 0, y: 0, width: size, height: size))
    image = back.makeImage()!
}
let rep = NSBitmapImageRep(cgImage: image)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
