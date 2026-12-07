// Renders Resources/AppIcon.icns and pics/icon.png. Run from the project folder:
//   swiftc -module-cache-path "$HOME/may/app/swift-module-cache" scripts/make_icon.swift -o /tmp/make_icon && /tmp/make_icon
import AppKit

// A screenshot viewfinder (four corner brackets) around 文 → A: text captured
// from the screen, in any script, coming out as English.
func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    func rgb(_ hex: Int, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }
    // Points on a 100×100 grid (y up) inside the icon body.
    func p(_ x: CGFloat, _ y: CGFloat) -> NSPoint { NSPoint(x: s * (0.1 + 0.008 * x), y: s * (0.1 + 0.008 * y)) }
    func u(_ v: CGFloat) -> CGFloat { s * 0.008 * v }

    // macOS icon grid: ~10% margin, rounded square with a soft shadow.
    let rect = NSRect(x: s * 0.1, y: s * 0.1, width: s * 0.8, height: s * 0.8)
    let body = NSBezierPath(roundedRect: rect, xRadius: s * 0.18, yRadius: s * 0.18)
    NSGraphicsContext.current?.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.3)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.01)
    shadow.shadowBlurRadius = s * 0.02
    shadow.set()
    NSColor.black.setFill(); body.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(colors: [rgb(0x7B5CFF), rgb(0x2EC5CE)])!.draw(in: body, angle: -60)

    // Viewfinder corner brackets.
    NSColor.white.setStroke()
    let corners: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(14, 86, 1, -1), (86, 86, -1, -1), (14, 14, 1, 1), (86, 14, -1, 1)]
    for (x, y, dx, dy) in corners {
        let b = NSBezierPath()
        b.move(to: p(x, y + dy * 18)); b.line(to: p(x, y)); b.line(to: p(x + dx * 18, y))
        b.lineWidth = u(6); b.lineCapStyle = .round; b.lineJoinStyle = .round
        b.stroke()
    }

    // 文 (top left, faded) → A (bottom right, bold white), joined by a small arrow.
    func glyph(_ text: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, center: NSPoint) {
        let font = NSFont.systemFont(ofSize: u(size), weight: weight)
        let str = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color])
        let b = str.size()
        str.draw(at: NSPoint(x: center.x - b.width / 2, y: center.y - b.height / 2))
    }
    glyph("文", size: 30, weight: .semibold, color: NSColor.white.withAlphaComponent(0.75), center: p(36, 62))
    glyph("A", size: 38, weight: .heavy, color: .white, center: p(64, 36))

    let arrow = NSBezierPath()
    arrow.move(to: p(52, 70)); arrow.curve(to: p(70, 54), controlPoint1: p(62, 70), controlPoint2: p(70, 64))
    arrow.move(to: p(64, 59)); arrow.line(to: p(70, 53)); arrow.line(to: p(76, 59))
    arrow.lineWidth = u(4); arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
    NSColor.white.withAlphaComponent(0.9).setStroke(); arrow.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for base in [16, 32, 128, 256, 512] {
    try render(base).write(to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    try render(base * 2).write(to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
try render(256).write(to: root.appendingPathComponent("pics/icon.png"))
let out = root.appendingPathComponent("Resources/AppIcon.icns")
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
print(p.terminationStatus == 0 ? "Wrote \(out.path)" : "iconutil failed")
