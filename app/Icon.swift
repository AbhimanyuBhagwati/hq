// Draws the hq icon: the word and its cursor. Used by build.sh.
import Cocoa

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4,
                           hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
let g = context.cgContext, space = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

// The tile, in the size and corner macOS icons use.
g.addPath(CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil))
g.clip()
g.setFillColor(color(0x12101f))
g.fill(CGRect(x: 0, y: 0, width: 1024, height: 1024))
for (hex, x, y, r) in [(0x5a4df0, 190.0, 880.0, 720.0), (0x138aae, 300.0, 120.0, 620.0), (0xa8357f, 930.0, 700.0, 640.0)] {
    let glow = CGGradient(colorsSpace: space, colors: [color(hex, 0.95), color(hex, 0)] as CFArray, locations: [0, 1])!
    g.drawRadialGradient(glow, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
}

let font = NSFont(name: "AvenirNext-Heavy", size: 430) ?? .systemFont(ofSize: 430, weight: .heavy)
let word = NSAttributedString(string: "hq", attributes: [.font: font, .foregroundColor: NSColor.white, .kern: -14])
let left = 512 - word.size().width / 2 + 4, base: CGFloat = 478
word.draw(at: NSPoint(x: left, y: base + font.descender))
g.setFillColor(color(0xff79c6))                                         // the waiting cursor, under the h where nothing hangs down
g.addPath(CGPath(roundedRect: CGRect(x: left + 26, y: base - 104, width: 246, height: 50), cornerWidth: 16, cornerHeight: 16, transform: nil))
g.fillPath()

context.flushGraphics()
NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"))
