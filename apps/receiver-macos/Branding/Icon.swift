// Run from Branding with swift Icon.swift, then iconutil -c icns ACV.iconset.
import AppKit

func color(_ rgb: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(rgb >> 16) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
            blue: CGFloat(rgb & 255) / 255, alpha: 1)
}
func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ radius: CGFloat) -> NSBezierPath {
    NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: radius, yRadius: radius)
}
func paint() {
    let base = tile(100, 100, 824, 824, 191)
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowBlurRadius = 22
    shadow.shadowOffset = NSSize(width: 0, height: -12)
    shadow.shadowColor = color(0x341700).withAlphaComponent(0.36)
    shadow.set()
    color(0xFFF3D4).setFill()
    base.fill()
    NSGraphicsContext.restoreGraphicsState()
    NSGradient(starting: color(0xFFFEF7), ending: color(0xFFE3AC))!.draw(in: base, angle: -90)
    let frame = tile(187, 331, 650, 441, 76)
    NSGradient(starting: color(0x493730), ending: color(0x231717))!.draw(in: frame, angle: -90)
    let screen = tile(226, 371, 572, 361, 42)
    NSGradient(colors: [color(0xB42B0C),color(0xFB740B), color(0xFFCB46)])!.draw(in: screen, angle: 55)
    color(0x2E201B).setFill()
    tile(471, 252, 82, 102, 8).fill()
    tile(372, 228, 280, 47, 23).fill()
    let drop = NSBezierPath()
    drop.move(to: CGPoint(x: 512, y: 690))
    drop.curve(to: CGPoint(x: 404, y: 517), controlPoint1: CGPoint(x: 485, y: 642), controlPoint2: CGPoint(x: 404, y: 586))
    drop.curve(to: CGPoint(x: 620, y: 517), controlPoint1: CGPoint(x: 404, y: 374), controlPoint2: CGPoint(x: 620, y: 374))
    drop.curve(to: CGPoint(x: 512, y: 690), controlPoint1: CGPoint(x: 620, y: 586), controlPoint2: CGPoint(x: 539, y: 642))
    drop.close()
    NSGradient(starting: color(0xFFFFFF), ending: color(0xFFF0BD))!.draw(in: drop, angle: -90)
    let reflection = NSBezierPath()
    reflection.move(to: CGPoint(x: 572, y: 523))
    reflection.curve(to: CGPoint(x: 523, y: 458), controlPoint1: CGPoint(x: 576, y: 495), controlPoint2: CGPoint(x: 556, y: 465))
    reflection.lineWidth = 24
    reflection.lineCapStyle = .round
    color(0xEB720C).setStroke()
    reflection.stroke()
}
try FileManager.default.createDirectory(atPath: "ACV.iconset", withIntermediateDirectories: true)
for points in [16,32,128,256,512] {
    for scale in [1,2] {
        let n = points * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: n, pixelsHigh: n,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)!
        let transform = NSAffineTransform()
        transform.scale(by: CGFloat(n)/1024)
        transform.concat()
        paint()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 2 ? "@2x" : ""
        let path = "ACV.iconset/icon_\(points)x\(points)\(suffix).png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
    }
}
