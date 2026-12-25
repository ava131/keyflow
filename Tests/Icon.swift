import AppKit

for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let side = base*scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:side,pixelsHigh:side,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        let context = NSGraphicsContext(bitmapImageRep:bitmap)!
        NSGraphicsContext.current = context
        context.cgContext.scaleBy(x:CGFloat(side)/100,y:CGFloat(side)/100)
        let baseShape = NSBezierPath(roundedRect:NSRect(x:9,y:9,width:82,height:82),xRadius:19,yRadius:19)
        NSGradient(starting:NSColor(srgbRed:0.06,green:0.09,blue:0.13,alpha:1),ending:NSColor(srgbRed:0.19,green:0.26,blue:0.32,alpha:1))!.draw(in:baseShape,angle:80)
        NSColor(srgbRed:0.45,green:0.95,blue:0.76,alpha:1).set()
        let path = NSBezierPath()
        path.lineWidth = 7
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        path.move(to:NSPoint(x:29,y:64))
        path.line(to:NSPoint(x:45,y:50))
        path.line(to:NSPoint(x:29,y:36))
        path.stroke()
        NSBezierPath(roundedRect:NSRect(x:50,y:32,width:22,height:7),xRadius:3,yRadius:3).fill()
        NSGraphicsContext.restoreGraphicsState()
        let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
        try bitmap.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:CommandLine.arguments[1]+"/"+name))
    }
}
