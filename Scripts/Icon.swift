// Draws the TV-Monitor app icon at every macOS size.
// Design: Big Sur–style rounded square with a soft blue-violet gradient, a thin-bezel flat panel
// on a minimal stand, and a glowing mint pulse line across the screen. No logos or brand marks.
// Usage: swift Scripts/Icon.swift <iconset dir> [preview.png]
import AppKit

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a) }

func draw(_ ctx: CGContext) {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    // Base tile with a soft drop shadow (Big Sur grid: 824 pt tile inside 1024 canvas).
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    let tilePath = CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0, 0, 0, 0.35))
    ctx.addPath(tilePath); ctx.setFillColor(color(30, 40, 90)); ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(tilePath); ctx.clip()
    let bg = CGGradient(colorsSpace: space, colors: [color(22, 28, 74), color(48, 74, 196), color(96, 118, 255)] as CFArray, locations: [0, 0.55, 1])!
    ctx.drawLinearGradient(bg, start: CGPoint(x: 180, y: 100), end: CGPoint(x: 844, y: 924), options: [])
    // Gentle highlight in the upper half.
    let shine = CGGradient(colorsSpace: space, colors: [color(255, 255, 255, 0.18), color(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(shine, startCenter: CGPoint(x: 512, y: 980), startRadius: 0, endCenter: CGPoint(x: 512, y: 980), endRadius: 620, options: [])
    ctx.restoreGState()

    // Stand: slim neck and a low, wide foot.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0, 0, 20, 0.35))
    ctx.setFillColor(color(214, 220, 240))
    ctx.addPath(CGPath(roundedRect: CGRect(x: 494, y: 262, width: 36, height: 70), cornerWidth: 10, cornerHeight: 10, transform: nil)); ctx.fillPath()
    ctx.addPath(CGPath(roundedRect: CGRect(x: 378, y: 238, width: 268, height: 34), cornerWidth: 17, cornerHeight: 17, transform: nil)); ctx.fillPath()
    ctx.restoreGState()

    // Thin-bezel panel.
    let panel = CGRect(x: 196, y: 318, width: 632, height: 400)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: color(0, 0, 30, 0.45))
    ctx.addPath(CGPath(roundedRect: panel, cornerWidth: 30, cornerHeight: 30, transform: nil))
    ctx.setFillColor(color(226, 231, 246)); ctx.fillPath()
    ctx.restoreGState()
    let screen = panel.insetBy(dx: 14, dy: 14)
    let screenPath = CGPath(roundedRect: screen, cornerWidth: 18, cornerHeight: 18, transform: nil)
    ctx.saveGState()
    ctx.addPath(screenPath); ctx.clip()
    let glass = CGGradient(colorsSpace: space, colors: [color(10, 14, 38), color(24, 30, 82), color(42, 40, 120)] as CFArray, locations: [0, 0.6, 1])!
    ctx.drawLinearGradient(glass, start: CGPoint(x: screen.minX, y: screen.minY), end: CGPoint(x: screen.maxX, y: screen.maxY), options: [])
    // Ambient screen glow behind the pulse.
    let glow = CGGradient(colorsSpace: space, colors: [color(80, 240, 200, 0.35), color(80, 240, 200, 0)] as CFArray, locations: [0, 1])!
    ctx.drawRadialGradient(glow, startCenter: CGPoint(x: 512, y: 520), startRadius: 0, endCenter: CGPoint(x: 512, y: 520), endRadius: 300, options: [])
    // Faint grid lines like a monitor graph.
    ctx.setStrokeColor(color(255, 255, 255, 0.06)); ctx.setLineWidth(3)
    for y in stride(from: screen.minY + 90, to: screen.maxY, by: 90) { ctx.move(to: CGPoint(x: screen.minX, y: y)); ctx.addLine(to: CGPoint(x: screen.maxX, y: y)) }
    ctx.strokePath()
    // Pulse line: soft wide glow, then the crisp stroke.
    let pulse = CGMutablePath()
    pulse.move(to: CGPoint(x: 236, y: 500))
    for p in [(390, 500), (446, 600), (520, 398), (590, 560), (634, 500), (788, 500)] { pulse.addLine(to: CGPoint(x: p.0, y: p.1)) }
    ctx.setLineJoin(.round); ctx.setLineCap(.round)
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 46, color: color(90, 255, 210, 0.9))
    ctx.addPath(pulse); ctx.setStrokeColor(color(120, 255, 220)); ctx.setLineWidth(26); ctx.strokePath()
    ctx.restoreGState()
    ctx.addPath(pulse); ctx.setStrokeColor(color(190, 255, 238)); ctx.setLineWidth(9); ctx.strokePath()
    // Glass reflection.
    let reflect = CGGradient(colorsSpace: space, colors: [color(255, 255, 255, 0.10), color(255, 255, 255, 0)] as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(reflect, start: CGPoint(x: screen.minX, y: screen.maxY), end: CGPoint(x: screen.midX, y: screen.midY), options: [])
    ctx.restoreGState()
    // Small power LED.
    ctx.setFillColor(color(120, 255, 220, 0.9))
    ctx.fillEllipse(in: CGRect(x: 505, y: 322, width: 14, height: 5))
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
