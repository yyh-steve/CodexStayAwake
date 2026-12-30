import AppKit

// Finder draws the live app and Applications icons over this image.
let width = 660
let height = 416
func color(_ rgb: Int, _ opacity: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat((rgb >> 8) & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: opacity)
}
func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: CGFloat(height) - y) }
func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
    NSRect(x: x, y: CGFloat(height)-y-h, width:w, height:h)
}
func label(_ title: String, at y: CGFloat, size: CGFloat, weight: NSFont.Weight,
           ink: Int, center: CGFloat = 330, limit: CGFloat = 610) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor:color(ink)]
    let bounds = (title as NSString).size(withAttributes:attributes)
    precondition(bounds.width <= limit, "Installer text exceeds its column")
    (title as NSString).draw(at: point(center-bounds.width/2, y+bounds.height/2), withAttributes:attributes)
}
func stroke(_ points: [(CGFloat, CGFloat)], thickness: CGFloat, ink: Int) {
    let line = NSBezierPath()
    line.move(to: point(points[0].0, points[0].1))
    for (x, y) in points.dropFirst() { line.line(to: point(x, y)) }
    line.lineCapStyle = .round
    line.lineJoinStyle = .round
    line.lineWidth = thickness
    color(ink).setStroke()
    line.stroke()
}
func canvas(_ scale:Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(bitmapDataPlanes:nil, pixelsWide:width*scale, pixelsHigh:height*scale,
        bitsPerSample:8, samplesPerPixel:4, hasAlpha:true, isPlanar:false, colorSpaceName:.deviceRGB,
        bytesPerRow:0,bitsPerPixel:0)!
    let context = NSGraphicsContext(bitmapImageRep:rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x:CGFloat(scale),y:CGFloat(scale))
    NSGradient(colors:[color(0xe0f6f0),color(0xf9fcfc),color(0xebf7f5)])!.draw(in:box(0,0,660,416),angle:70)
    // Fine curves echo the waveform in the menu bar and on the project cover.
    for i in 0..<16 {
        let t = CGFloat(i)
        let curve = NSBezierPath()
        curve.move(to:point(-18,32 + 4.6*t))
        curve.curve(to:point(207,-18),controlPoint1:point(68,86+4*t),
                    controlPoint2:point(90+t,4+t))
        curve.lineWidth = 0.7
        color(0x069c7d,0.13).setStroke()
        curve.stroke()
        let end = NSBezierPath()
        end.move(to:point(457,450))
        end.curve(to:point(690,282+5*t),controlPoint1:point(585,422-t),
                  controlPoint2:point(577,293+5*t))
        end.lineWidth = 0.7
        color(0x069c7d,0.12).setStroke()
        end.stroke()
    }
    stroke([(232,42),(241,42),(245,37),(250,50),(255,30),(260,44),(264,40),(271,40)],
           thickness:2.3, ink:0x008268)
    label("LongTaskGuard",at:41,size:19,weight:.bold,ink:0x006d5b,center:359,limit:162)
    label("将「长任务守护」拖入「应用程序」",at:88,size:26,weight:.bold,ink:0x103a3c)
    label("Drag the app to Applications",at:121,size:16,weight:.medium,ink:0x496869)
    for x in [166,494] {
        let center = CGFloat(x)
        let slot = NSBezierPath(roundedRect:box(center-84,155,168,169),xRadius:27,yRadius:27)
        color(0xffffff,0.78).setFill()
        slot.fill()
        color(0x007f69,0.11).setStroke()
        slot.lineWidth=1
        slot.stroke()
    }
    stroke([(288,225),(372,225)],thickness:6,ink:0x00856d)
    stroke([(353,207),(372,225),(353,243)],thickness:6,ink:0x00856d)
    label("安装后从「应用程序」打开，在菜单栏查看守护状态",at:357,size:15,
          weight:.semibold,ink:0x12524c)
    label("Open the installed app, then look for its menu bar icon.",at:382,size:13,
          weight:.regular,ink:0x416866)
    NSGraphicsContext.restoreGraphicsState()
    rep.size = NSSize(width:width,height:height)
    return rep
}

let images = [canvas(1),canvas(2)]
let url = URL(fileURLWithPath:CommandLine.arguments[1])
let data = NSBitmapImageRep.representationOfImageReps(in: images, using: .tiff, properties: [.compressionMethod: NSBitmapImageRep.TIFFCompression.lzw.rawValue])!
try data.write(to:url)
