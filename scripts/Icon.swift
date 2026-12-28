import AppKit
let sheet = NSImage(contentsOfFile:"SAND/Resources/spritesheet-extended.png")!
let folder = URL(fileURLWithPath:CommandLine.arguments[1])
for size in [16,32,128,256,512] {
    for scale in [1,2] {
        let pixels = size * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:pixels,pixelsHigh:pixels,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep:rep)
        let k = CGFloat(pixels)/1024
        NSColor(srgbRed:1,green:0.91,blue:0.46,alpha:1).setFill()
        NSBezierPath(roundedRect:NSRect(x:64*k,y:64*k,width:896*k,height:896*k),xRadius:206*k,yRadius:206*k).fill()
        sheet.draw(in:NSRect(x:128*k,y:115*k,width:768*k,height:832*k),
                   from:NSRect(x:192*2,y:208*7,width:192,height:208),operation:.sourceOver,fraction:1)
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using:.png,properties:[:])!.write(to:folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
