import AppKit
let dir = CommandLine.arguments[1]
for n in [16,32,128,256,512] {
    for scale in [1,2] {
        let s = n*scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:s,pixelsHigh:s,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let ctx = NSGraphicsContext(bitmapImageRep:rep)!
        NSGraphicsContext.current=ctx
        ctx.cgContext.scaleBy(x:CGFloat(s)/1024,y:CGFloat(s)/1024)
        let base=NSBezierPath(roundedRect:NSRect(x:90,y:90,width:844,height:844),xRadius:192,yRadius:192)
        NSGradient(starting:NSColor(calibratedRed:0.08,green:0.12,blue:0.33,alpha:1),ending:NSColor(calibratedRed:0.12,green:0.4,blue:0.98,alpha:1))!.draw(in:base,angle:65)
        let monitor=NSBezierPath(roundedRect:NSRect(x:218,y:366,width:588,height:376),xRadius:62,yRadius:62)
        NSColor.white.setStroke();monitor.lineWidth=43;monitor.stroke()
        let stand=NSBezierPath();stand.move(to:NSPoint(x:390,y:276));stand.line(to:NSPoint(x:634,y:276));stand.lineCapStyle = .round;stand.lineWidth=44;stand.stroke()
        let line=NSBezierPath()
        line.move(to:NSPoint(x:302,y:550))
        for (x,y) in [(402,550),(464,662),(550,449),(614,550),(720,550)]{line.line(to:NSPoint(x:x,y:y))}
        NSColor.systemMint.setStroke();line.lineJoinStyle = .round;line.lineCapStyle = .round;line.lineWidth=42;line.stroke()
        ctx.flushGraphics()
        try rep.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:"\(dir)/icon_\(n)x\(n)\(scale==2 ? "@2x":"").png"))
    }
}
