import AppKit
let image = NSImage(size: NSSize(width: 1024, height: 1024), flipped: false) { _ in
    let tile = NSBezierPath(roundedRect: NSRect(x: 76, y: 76, width: 872, height: 872), xRadius: 198, yRadius: 198)
    NSGradient(starting: NSColor(srgbRed: 0.12, green: 0.20, blue: 0.33, alpha: 1),
               ending: NSColor(srgbRed: 0.05, green: 0.10, blue: 0.19, alpha: 1))?.draw(in: tile, angle: -90)
    NSColor.white.setStroke()
    let mark = NSBezierPath()
    mark.lineWidth = 55
    mark.lineJoinStyle = .round
    mark.lineCapStyle = .round
    mark.move(to: NSPoint(x: 243,y: 395))
    mark.line(to: NSPoint(x: 243,y: 625))
    mark.line(to: NSPoint(x: 370,y: 475))
    mark.line(to: NSPoint(x: 497,y: 625))
    mark.line(to: NSPoint(x: 497,y: 395))
    mark.stroke()
    NSColor(srgbRed: 0.36, green: 0.88, blue: 0.75, alpha: 1).setStroke()
    let arrow = NSBezierPath()
    arrow.lineWidth = 55
    arrow.lineCapStyle = .round
    arrow.lineJoinStyle = .round
    arrow.move(to: NSPoint(x: 691,y: 625))
    arrow.line(to: NSPoint(x: 691,y: 395))
    arrow.move(to: NSPoint(x: 599,y: 487))
    arrow.line(to: NSPoint(x: 691,y: 395))
    arrow.line(to: NSPoint(x: 783,y: 487))
    arrow.stroke()
    return true
}
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
