import AppKit

// Offline renderer. The two READMEs use the same measured UTC samples.
struct Sample {
    let date: Date
    let total: Int
}

let utc = DateFormatter()
utc.locale = Locale(identifier: "en_US_POSIX")
utc.timeZone = TimeZone(secondsFromGMT: 0)

func load(_ path: String) throws -> [Sample] {
    utc.dateFormat = "yyyy-MM-dd'T'HH:mm'Z'"
    let rows = try String(contentsOfFile: path, encoding: .utf8).split(separator: "\n")
    var points: [Sample] = []
    for row in rows {
        let fields = row.split(separator: " ")
        guard fields.count == 2, let date = utc.date(from: String(fields[0])),
              let count = Int(fields[1]), count >= 0,
              date > (points.last?.date ?? .distantPast),
              count >= (points.last?.total ?? 0) else { throw CocoaError(.fileReadCorruptFile) }
        points.append(Sample(date: date, total: count))
    }
    guard points.count >= 2 else { throw CocoaError(.fileReadCorruptFile) }
    return points
}

func color(_ hex: Int, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func draw(_ points: [Sample], english: Bool, output: String) throws {
    let first = points.first!, last = points.last!
    let width = 1440, height = 540
    let image = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    defer { NSGraphicsContext.restoreGraphicsState() }
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: image)
    let rect = NSRect(x: 0, y: 0, width: width, height: height)
    let mint = color(0x72F4C9), white = color(0xF4FFFC), pale = color(0xB6D6D3)
    let outline = NSBezierPath(roundedRect: rect, xRadius: 28, yRadius: 28)
    outline.addClip()
    // Flat strips avoid gradient dithering, which makes README images large.
    let start = color(0x071E26), end = color(0x0A4945)
    for x in 0..<width {
        start.blended(withFraction: CGFloat(x)/CGFloat(width), of: end)!.setFill()
        NSRect(x: x, y: 0, width: 1, height: height).fill()
    }

    func label(_ s: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, _ ink: NSColor,
               _ weight: NSFont.Weight = .medium, _ align: CGFloat = 0.5) {
        let style: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight), .foregroundColor: ink]
        let text = s as NSString, extent = text.size(withAttributes: style)
        text.draw(at: NSPoint(x: x - extent.width * align, y: y - extent.height / 2), withAttributes: style)
    }
    func line(_ a: NSPoint, _ b: NSPoint, _ ink: NSColor, _ weight: CGFloat) {
        let path = NSBezierPath()
        path.move(to: a); path.line(to: b)
        path.lineWidth = weight; path.lineCapStyle = .round
        ink.setStroke(); path.stroke()
    }
    func dot(_ p: NSPoint, _ r: CGFloat, _ ink: NSColor) {
        ink.setFill()
        NSBezierPath(ovalIn: NSRect(x: p.x-r, y: p.y-r, width: 2*r, height: 2*r)).fill()
    }

    // Use elapsed time, not the sample index, to preserve gaps in collection.
    let left: CGFloat = 130, right: CGFloat = 1330, base: CGFloat = 98, top: CGFloat = 382
    let span = last.date.timeIntervalSince(first.date)
    let peak = max(1, last.total)
    let gridStep = max(1, Int(ceil(Double(peak) / 4)))
    let gridRows = Int(ceil(Double(peak) / Double(gridStep)))
    let ticks = CGFloat(gridStep * gridRows)
    let coords = points.map { point in
        NSPoint(x: left + (right-left) * point.date.timeIntervalSince(first.date) / span,
                y: base + (top-base) * CGFloat(point.total) / ticks)
    }
    let icon = NSPoint(x: 74, y: 479)
    dot(icon, 28, color(0x72F4C9, 0.13))
    line(NSPoint(x:74,y:492), NSPoint(x:74,y:473),mint,4)
    for x in [65,83] { line(NSPoint(x:74,y:473), NSPoint(x:x,y:482),mint,4) }
    line(NSPoint(x:62,y:466),NSPoint(x:86,y:466),mint,4)
    label(english ? "Cumulative DMG downloads" : "DMG 累计下载", 121, 479, 35, white, .bold, 0)
    utc.dateFormat = "yyyy.MM.dd"
    let range = utc.string(from:first.date) + "  –  " + utc.string(from:last.date)
    label(range + "   UTC", 1384, 479, 25, pale, .regular, 1)
    for row in 0...gridRows {
        let y = base + (top-base) * CGFloat(row) / CGFloat(gridRows)
        line(NSPoint(x:left, y:y), NSPoint(x:right, y:y),color(0xCFFDF2, row == 0 ? 0.30 : 0.14),1.5)
        label(String(row*gridStep), left-38, y, 25, pale, .regular, 1)
    }
    let graph = NSBezierPath()
    graph.move(to: coords[0])
    for pt in coords.dropFirst() { graph.line(to: pt) }
    let fill = graph.copy() as! NSBezierPath
    fill.line(to: NSPoint(x:right, y:base)); fill.line(to: NSPoint(x:left, y:base)); fill.close()
    NSGraphicsContext.saveGraphicsState()
    fill.addClip()
    for y in Int(base)..<Int(top) {
        color(0x40DDB4, 0.015 + 0.265 * (CGFloat(y)-base)/(top-base)).setFill()
        NSRect(x: left, y: CGFloat(y), width: right-left, height: 1).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    graph.lineJoinStyle = .round; graph.lineCapStyle = .round; graph.lineWidth = 6
    mint.setStroke(); graph.stroke()
    // Keep labels readable if samples are taken close together.
    var previousX: CGFloat = -.infinity
    utc.dateFormat = span > 31536000 ? "yy.MM.dd" : "MM/dd"
    for (i, pt) in coords.enumerated() {
        let final = i == coords.count - 1
        guard final || (pt.x - previousX > 138 && right - pt.x > 138) else {
            dot(pt, 4, mint)
            continue
        }
        previousX = pt.x
        if final { dot(pt, 23, color(0x72F4C9,0.20)) }
        dot(pt, final ? 12 : 9, mint)
        dot(pt, 4, color(0x0B3939))
        label(String(points[i].total), pt.x, pt.y+38, 32, final ? mint : white, .bold)
        label(utc.string(from: points[i].date), pt.x, 50, 28, pale, .medium)
    }
    try image.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: output), options: .atomic)
}

let history = try load(CommandLine.arguments.dropFirst().first ?? "BuildTools/dmg-downloads.txt")
for lang in ["zh","en"] {
    try draw(history, english: lang == "en", output: ".build/dmg-history-\(lang).png")
}
