// Draws the Agents app icon (1024x1024) and writes PNG to argv[1].
import AppKit
let S: CGFloat = 1024
let img = NSImage(size: NSSize(width: S, height: S))
img.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext
func rgb(_ h: UInt32, _ a: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((h >> 16) & 255) / 255, green: CGFloat((h >> 8) & 255) / 255, blue: CGFloat(h & 255) / 255, alpha: a)
}
// Body on the macOS icon grid: 824pt squircle, centred, slight drop shadow.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let path = NSBezierPath(roundedRect: body, xRadius: 185, yRadius: 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 28, color: NSColor.black.withAlphaComponent(0.35).cgColor)
rgb(0x1E2024).setFill(); path.fill()
ctx.restoreGState()
NSGradient(starting: rgb(0x2B2E34), ending: rgb(0x1A1C20))!.draw(in: path, angle: -90)
rgb(0xFFFFFF, 0.06).setStroke(); path.lineWidth = 3; path.stroke()

// Three agent rows, like the sidebar: status dot + name bar. The middle one needs you.
let rows: [(dot: NSColor, bar: NSColor, w: CGFloat)] = [
    (rgb(0x7E858F), rgb(0xC9CDD2, 0.55), 380),
    (rgb(0xE3A857), rgb(0xECEEF0), 470),
    (rgb(0x7E858F), rgb(0xC9CDD2, 0.55), 300),
]
let left: CGFloat = 250, h: CGFloat = 76, gap: CGFloat = 70
let total = CGFloat(rows.count) * h + CGFloat(rows.count - 1) * gap
var y = S / 2 + total / 2 - h
for r in rows {
    r.dot.setFill(); NSBezierPath(ovalIn: NSRect(x: left, y: y, width: h, height: h)).fill()
    r.bar.setFill()
    NSBezierPath(roundedRect: NSRect(x: left + h + 44, y: y + 8, width: r.w, height: h - 16), xRadius: (h - 16) / 2, yRadius: (h - 16) / 2).fill()
    y -= h + gap
}
img.unlockFocus()
let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
