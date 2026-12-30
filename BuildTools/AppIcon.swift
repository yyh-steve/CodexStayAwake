import AppKit

// Draw the native icon at each requested pixel density to avoid interpolation artifacts.
let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
func icon(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(pixels)/1024, y: CGFloat(pixels)/1024)
    let b = NSBezierPath(roundedRect: NSRect(x: 93, y: 93, width: 838, height: 838), xRadius: 194, yRadius: 194)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0,height: -14), blur: 32, color: NSColor.black.withAlphaComponent(0.24).cgColor)
    NSColor(srgbRed: 0,green: 0.35,blue: 0.29,alpha: 1).setFill()
    b.fill()
    cg.restoreGState()
    NSGradient(colors: [NSColor(srgbRed: 0.12,green: 0.81,blue: 0.65,alpha: 1), NSColor(srgbRed: 0,green: 0.52,blue: 0.43,alpha: 1),
                        NSColor(srgbRed: 0.015,green: 0.31,blue: 0.32,alpha: 1)])!.draw(in: b, angle: -65)
    NSColor.white.withAlphaComponent(0.32).setStroke()
    b.lineWidth = 6
    b.stroke()
    let shield = NSBezierPath()
    shield.move(to: .init(x: 512,y: 822))
    shield.curve(to: .init(x: 773,y: 741),controlPoint1: .init(x: 583,y: 817),controlPoint2: .init(x: 689,y: 767))
    shield.line(to: .init(x: 773,y: 533))
    shield.curve(to: .init(x: 512,y: 202),controlPoint1: .init(x: 773,y: 355),controlPoint2: .init(x: 627,y: 246))
    shield.curve(to: .init(x: 251,y: 533),controlPoint1: .init(x: 397,y: 246),controlPoint2: .init(x: 251,y: 355))
    shield.line(to: .init(x: 251,y: 741))
    shield.curve(to: .init(x: 512,y: 822),controlPoint1: .init(x: 335,y: 767),controlPoint2: .init(x: 441,y: 817))
    shield.close()
    let bolt = NSBezierPath()
    bolt.move(to: .init(x: 571,y: 735))
    for (x,y) in [(365,489),(488,489),(451,300),(659,561),(536,561)] {
        bolt.line(to:.init(x:x,y:y))
    }
    bolt.close()
    shield.append(bolt)
    shield.windingRule = .evenOdd
    NSColor.white.setFill()
    shield.fill()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using:.png, properties:[:])!
}
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let filename = "icon_\(points)x\(points)\(scale == 1 ? "" : "@2x").png"
        try icon(points*scale).write(to: directory.appendingPathComponent(filename))
    }
}
