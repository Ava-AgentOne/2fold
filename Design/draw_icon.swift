// 2fold's app icon, drawn on the macOS icon grid (a 1024 canvas, an 824-point rounded
// square in the middle, as Baro's icon). Two pages of a twofold on a deep-blue tile; the
// front page has a coral heading mark and grey lines of text.
//
//   swift Design/draw_icon.swift Design/icon-1024.png
//
// build-icon.sh turns that picture into Resources/AppIcon.icns.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
let tileShape = NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185)

// Tile with a soft shadow, darker towards the bottom, and a thin light rim at the top.
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.32)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -10)
shadow.set()
rgb(30, 50, 140).setFill()
tileShape.fill()
NSGraphicsContext.restoreGraphicsState()
NSGradient(starting: rgb(58, 96, 222), ending: rgb(22, 34, 104))!.draw(in: tileShape, angle: -90)
NSGraphicsContext.saveGraphicsState()
tileShape.addClip()
let rim = NSBezierPath(roundedRect: tile.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
rim.lineWidth = 4
NSGradient(starting: NSColor.white.withAlphaComponent(0.28), ending: NSColor.white.withAlphaComponent(0))!.draw(in: rim, angle: -90)

/// A page centred at `center`, turned by `degrees`, with its top-right corner folded.
func drawPage(center: NSPoint, size: NSSize, degrees: CGFloat, fill: NSColor, fold: NSColor, lines: Bool) {
    NSGraphicsContext.saveGraphicsState()
    let turn = NSAffineTransform()
    turn.translateX(by: center.x, yBy: center.y)
    turn.rotate(byDegrees: degrees)
    turn.concat()

    let w = size.width, h = size.height, r: CGFloat = 34, f: CGFloat = 118
    let left = -w / 2, right = w / 2, bottom = -h / 2, top = h / 2
    let body = NSBezierPath()
    body.move(to: NSPoint(x: left + r, y: bottom))
    body.line(to: NSPoint(x: right - r, y: bottom))
    body.appendArc(withCenter: NSPoint(x: right - r, y: bottom + r), radius: r, startAngle: 270, endAngle: 360)
    body.line(to: NSPoint(x: right, y: top - f))
    body.line(to: NSPoint(x: right - f, y: top))
    body.line(to: NSPoint(x: left + r, y: top))
    body.appendArc(withCenter: NSPoint(x: left + r, y: top - r), radius: r, startAngle: 90, endAngle: 180)
    body.line(to: NSPoint(x: left, y: bottom + r))
    body.appendArc(withCenter: NSPoint(x: left + r, y: bottom + r), radius: r, startAngle: 180, endAngle: 270)
    body.close()

    NSGraphicsContext.saveGraphicsState()
    let pageShadow = NSShadow()
    pageShadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    pageShadow.shadowBlurRadius = 30
    pageShadow.shadowOffset = NSSize(width: 0, height: -14)
    pageShadow.set()
    fill.setFill()
    body.fill()
    NSGraphicsContext.restoreGraphicsState()

    // The folded corner.
    let flap = NSBezierPath()
    flap.move(to: NSPoint(x: right - f, y: top))
    flap.line(to: NSPoint(x: right - f + 12, y: top - f + 12))
    flap.line(to: NSPoint(x: right, y: top - f))
    flap.close()
    fold.setFill()
    flap.fill()

    if lines {
        // A coral heading mark, then lines of text.
        let coral = rgb(255, 106, 74)
        let hash = NSAttributedString(string: "#", attributes: [
            .font: NSFont.systemFont(ofSize: 132, weight: .black), .foregroundColor: coral])
        hash.draw(at: NSPoint(x: left + 58, y: top - 212))
        coral.setFill()
        NSBezierPath(roundedRect: NSRect(x: left + 150, y: top - 160, width: 196, height: 38), xRadius: 19, yRadius: 19).fill()
        let grey = rgb(196, 190, 178)
        let widths: [CGFloat] = [370, 330, 352, 236, 318, 190]
        for (i, width) in widths.enumerated() {
            grey.setFill()
            let y = top - 262 - CGFloat(i) * 56
            NSBezierPath(roundedRect: NSRect(x: left + 62, y: y, width: width, height: 24), xRadius: 12, yRadius: 12).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
}

drawPage(center: NSPoint(x: 548, y: 520), size: NSSize(width: 500, height: 620), degrees: 7,
         fill: rgb(226, 220, 206), fold: rgb(196, 189, 172), lines: false)
drawPage(center: NSPoint(x: 494, y: 498), size: NSSize(width: 500, height: 620), degrees: -4,
         fill: rgb(252, 249, 242), fold: rgb(222, 215, 199), lines: true)
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
