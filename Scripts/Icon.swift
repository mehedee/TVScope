// Draws the TVScope app icon at every macOS size.
// Design: "Scope". A deep blue rounded square, a pale TV screen on a low stand, and a lens ring
// centred on it. Few large shapes so it still reads at 16 px. No logos or brand marks.
// Usage: swift Scripts/Icon.swift <iconset dir> [preview.png]
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }

func draw(_ ctx: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // Base tile with a soft drop shadow (macOS grid: 824 pt tile inside 1024 canvas).
    let tilePath = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(color(12, 68, 124)); ctx.fillPath()
    ctx.restoreGState()
    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [color(6, 40, 82), color(20, 92, 160)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // Stand, then the screen.
    ctx.setFillColor(color(181, 212, 244))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 392, y: 252, width: 240, height: 44), cornerWidth: 22, cornerHeight: 22, transform: nil)); ctx.fillPath()
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: color(0, 10, 40, 0.4))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 212, y: 340, width: 600, height: 416), cornerWidth: 72, cornerHeight: 72, transform: nil))
    ctx.setFillColor(color(230, 241, 251)); ctx.fillPath()
    ctx.restoreGState()

    // Lens.
    let c = CGPoint(x: 512, y: 548)
    ctx.setStrokeColor(color(24, 95, 165)); ctx.setLineWidth(52)
    ctx.strokeEllipse(in: CGRect(x: c.x - 122, y: c.y - 122, width: 244, height: 244))
    ctx.setFillColor(color(55, 138, 221))
    ctx.fillEllipse(in: CGRect(x: c.x - 46, y: c.y - 46, width: 92, height: 92))
}

func render(_ px: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext
    cg.interpolationQuality = .high
    cg.scaleBy(x: CGFloat(px) / 1024, y: CGFloat(px) / 1024)
    draw(cg)
    ctx.flushGraphics()
    return rep
}

let dir = CommandLine.arguments[1]
try? FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let png = render(n * scale).representation(using: .png, properties: [:])!
        try png.write(to: URL(fileURLWithPath: "\(dir)/icon_\(n)x\(n)\(scale == 2 ? "@2x" : "").png"))
    }
}
if CommandLine.arguments.count > 2 {
    try render(1024).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
}
