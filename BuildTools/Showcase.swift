import AppKit

// Reproducible README / social cards. The only inputs are the app icon and
// the checked-in demo panel, never a live desktop or a user's task list.
let width = 1280
let height = 640
func color(_ value: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
            green: CGFloat((value >> 8) & 255) / 255,
            blue: CGFloat(value & 255) / 255, alpha: alpha)
}
func point(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: x, y: CGFloat(height) - y) }
func frame(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) -> NSRect {
    NSRect(x: x, y: CGFloat(height) - y - h, width: w, height: h)
}
func circle(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ c: NSColor) {
    c.setFill()
    NSBezierPath(ovalIn: frame(x-r, y-r, 2*r, 2*r)).fill()
}

@discardableResult
func text(_ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ weight: NSFont.Weight,
          _ ink: NSColor, kern: CGFloat = 0, limit: CGFloat = 690) -> CGFloat {
    let font = NSFont.systemFont(ofSize: size, weight: weight)
    let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: ink, .kern: kern]
    let label = value as NSString
    let b = label.size(withAttributes: attrs)
    precondition(b.width <= limit, "Showcase text exceeds its column")
    label.draw(at: point(x, y+b.height), withAttributes: attrs)
    return b.width
}

func glow(_ cg: CGContext, _ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ rgb: Int, _ strength: CGFloat) {
    let stops = [color(rgb,strength).cgColor, color(rgb,0).cgColor] as CFArray
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: stops, locations: [0,1])!
    cg.drawRadialGradient(gradient, startCenter: point(x,y), startRadius: 0,
                          endCenter: point(x,y), endRadius: r, options: [])
}

func background(_ cg: CGContext) {
    let bounds = frame(0,0,1280,640)
    NSGradient(colors: [color(0x061B23),color(0x083233),color(0x126553)])!.draw(in: bounds, angle: -20)
    glow(cg, 1020, 260, 550, 0x14BB96, 0.8)
    glow(cg, 1240, 20, 350, 0x9DFCE1, 0.46)
    glow(cg, 210, 685, 540, 0x034D49, 0.70)
    // Contours carry the pulse of the running task across the card.
    for i in 0..<34 {
        let t = CGFloat(i) / 33
        let line = NSBezierPath()
        line.move(to: point(-30, 485 + t*210))
        line.curve(to: point(692, 425 + t*179),
                   controlPoint1: point(320,460 + t*280), controlPoint2: point(541,651 - t*164))
        line.curve(to: point(1310, 82 + t*366),
                   controlPoint1: point(843,199 + t*522), controlPoint2: point(1107,440 - t*258))
        line.lineWidth = 1.1
        color(0x71F4D5, 0.05 + 0.12 * t).setStroke()
        line.stroke()
    }
    for i in 0..<85 {
        let x = CGFloat(31 + (i * 281 + i*i * 73) % 1237)
        let y = CGFloat(15 + (i * 71 + i*i * 53) % 596)
        if x < 645 && y > 110 && y < 435 { continue }
        if x < 470 && y < 112 { continue }
        circle(x, y, i % 7 == 0 ? 1.6 : 0.85, color(0xBBF9EB, 0.22 + CGFloat(i % 4)*0.09))
    }
    // A single continuous pulse in front of the background contours.
    let pulse = NSBezierPath()
    pulse.move(to: point(69,493))
    for (x, y) in [(124,493),(134,484),(146,505),(161,449),(177,528),(190,481),(201,493),(327,493)] {
        pulse.line(to: point(CGFloat(x),CGFloat(y)))
    }
    pulse.curve(to:point(819,401),controlPoint1:point(629,493),controlPoint2:point(625,516))
    pulse.lineWidth = 2.6
    pulse.lineJoinStyle = .round
    pulse.lineCapStyle = .round
    cg.saveGState()
    cg.setShadow(offset: .zero, blur: 12, color: color(0x4DFAD2,0.65).cgColor)
    color(0x5AF6CC,0.83).setStroke()
    pulse.stroke()
    cg.restoreGState()
    circle(69,493,5,color(0x75FFDD))
}

func render(english: Bool, icon: NSImage, panel: NSImage) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let ctx = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = ctx
    ctx.imageInterpolation = .high
    let cg = ctx.cgContext
    background(cg)
    let white = color(0xF7FFFC)
    let mint = color(0x7BFFDD)
    let soft = color(0xCDE8E4)
    icon.draw(in: frame(59,50,78,78))
    let wordWidth = text("CodexStayAwake",147,70,32,.semibold,white,kern:-0.9,limit:368)
    if !english { text("Codex 防休眠", 169+wordWidth, 76, 21, .medium, soft,limit:260) }
    if english {
        text("Screen off.",65,169,76,.bold,white,kern:-1.6)
        text("Codex at work.",65,249,76,.bold,mint,kern:-1.6)
        text("Your Mac stays awake for local Codex tasks.",69,368,26,.medium,soft,kern:-0.4)
        text("When they finish, macOS handles sleep again.",69,404,26,.medium,soft,kern:-0.4)
    } else {
        text("屏幕熄了，",65,163,70,.bold,white,kern:-1.7)
        text("Codex 继续跑。",65,247,74,.bold,mint,kern:-1.7)
        text("自动跟随本机任务，防止 Mac 空闲休眠。",69,366,26,.medium,soft)
        text("确认任务结束后，自动解除守护。",69,404,26,.medium,soft)
    }
    let footer = english ? ["macOS 14+", "Menu bar app", "Runs locally"] : ["macOS 14+", "菜单栏工具", "本机运行"]
    var x: CGFloat = 69
    for (i,label) in footer.enumerated() {
        if i > 0 {
            circle(x+20,571,2.6,color(0x72E5CB))
            x += 40
        }
        x += text(label,x,557,21,.medium,color(0xE3F5F1))
    }
    let pw: CGFloat = 357
    let ph = (pw * panel.size.height / panel.size.width).rounded()
    let box = frame(807, ((640-ph)/2).rounded(), pw, ph)
    let shape = NSBezierPath(roundedRect: box, xRadius: 18, yRadius: 18)
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0,height: -20), blur: 45, color: color(0x000B12,0.42).cgColor)
    NSColor.white.setFill()
    shape.fill()
    cg.restoreGState()
    cg.saveGState()
    shape.addClip()
    panel.draw(in: box)
    cg.restoreGState()
    shape.lineWidth = 1
    color(0xFFFFFF,0.85).setStroke()
    shape.stroke()
    let output = english ? ".build/showcase-en.png" : ".build/showcase-zh.png"
    let bytes = bitmap.representation(using: .png, properties: [:])!
    precondition(bytes.count < 1_000_000)
    try bytes.write(to: URL(fileURLWithPath:output))
    print(output, width, height, bytes.count)
}

let icon = NSImage(contentsOfFile: ".build/showcase.iconset/icon_256x256.png")!
let panel = NSImage(contentsOfFile: "Docs/守护面板.png")!
try render(english: false, icon: icon, panel: panel)
try render(english: true, icon: icon, panel: panel)

// GitHub strips CSS. Keep the linked buttons legible in light and dark mode
// without a remote badge service. The label and link also appear as text.
func downloadButton(english: Bool) throws {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 536, pixelsHigh: 112,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: 2, y: 2)
    let pill = NSBezierPath(roundedRect: NSRect(x: 0.5, y: 0.5, width: 267, height: 55),
                            xRadius: 14, yRadius: 14)
    NSGradient(colors: [color(0x007E65), color(0x005B51)])!.draw(in: pill, angle: -8)
    color(0x49C9AA, 0.7).setStroke()
    pill.lineWidth = 0.8
    pill.stroke()
    let arrow = NSBezierPath()
    arrow.move(to: NSPoint(x: 29, y: 39))
    arrow.line(to: NSPoint(x: 29, y: 24))
    arrow.move(to: NSPoint(x: 23, y: 30))
    arrow.line(to: NSPoint(x: 29, y: 24))
    arrow.line(to: NSPoint(x: 35, y: 30))
    arrow.move(to: NSPoint(x: 19, y: 24))
    arrow.line(to: NSPoint(x: 19, y: 18))
    arrow.line(to: NSPoint(x: 39, y: 18))
    arrow.line(to: NSPoint(x: 39, y: 24))
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.lineWidth = 2.2
    color(0xB2FFE8).setStroke()
    arrow.stroke()
    color(0xCEFFED, 0.38).setFill()
    NSRect(x: 201, y: 15, width: 0.7, height: 26).fill()
    func title(_ string: String, _ x: CGFloat, _ size: CGFloat, _ maxWidth: CGFloat, _ ink: NSColor) {
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .semibold), .foregroundColor: ink]
        let label = string as NSString
        let dims = label.size(withAttributes: style)
        precondition(dims.width <= maxWidth)
        label.draw(at: NSPoint(x: x-dims.width/2, y: 28-dims.height/2), withAttributes: style)
    }
    title(english ? "Download for Mac" : "下载 macOS 版", 120, english ? 16 : 18, 147, .white)
    title("DMG", 234, 14, 48, color(0xC9FFF0))
    let filename = english ? ".build/download-en.png" : ".build/download-zh.png"
    let bytes = bitmap.representation(using: .png, properties: [:])!
    try bytes.write(to: URL(fileURLWithPath: filename))
    print(filename, bytes.count)
}

try downloadButton(english: false)
try downloadButton(english: true)
