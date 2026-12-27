import AppKit
let dir=URL(fileURLWithPath:"Icon.iconset")
try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
func color(_ r:CGFloat,_ g:CGFloat,_ b:CGFloat)->NSColor {NSColor(srgbRed:r,green:g,blue:b,alpha:1)}
for base in [16,32,128,256,512] {
    for scale in 1...2 {
        let size=base*scale
        let img=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:size,pixelsHigh:size,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        NSGraphicsContext.current=NSGraphicsContext(bitmapImageRep:img)
        let f=CGFloat(size)/1024; NSGraphicsContext.current!.cgContext.scaleBy(x:f,y:f)
        let tile=NSBezierPath(roundedRect:CGRect(x:98,y:98,width:828,height:828),xRadius:192,yRadius:192)
        NSGraphicsContext.saveGraphicsState()
        let shade=NSShadow();shade.shadowColor=NSColor.black.withAlphaComponent(0.28);shade.shadowBlurRadius=22*f;shade.shadowOffset=NSSize(width:0,height:-13*f);shade.set();tile.fill()
        NSGraphicsContext.restoreGraphicsState()
        NSGradient(colors:[color(0.31,0.91,0.77),color(0.02,0.60,0.58),color(0.01,0.27,0.44)])!.draw(in:tile,angle:-58)
        NSColor.white.setFill()
        for (i,h) in [450,315,165,245,385,518].enumerated() {
            NSBezierPath(roundedRect:CGRect(x:225+i*101,y:512-h/2,width:69,height:h),xRadius:34,yRadius:34).fill()
        }
        NSGraphicsContext.current=nil
        let name="icon_\(base)x\(base)"+(scale==1 ? "":"@2x")+".png"
        try img.representation(using:.png,properties:[:])!.write(to:dir.appendingPathComponent(name))
    }
}
