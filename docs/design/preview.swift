import AppKit

let app = NSApplication.shared
let names = ["sun.max.fill", "sun.min", "lightbulb.max.fill", "lamp.desk.fill", "sun.horizon.fill"]
let labels = ["Sun", "Fine rays", "Bulb", "Desk lamp", "Sunrise"]
let width = 800
let height = 328
let bitmap = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width * 2, pixelsHigh: height * 2, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0,
    bitsPerPixel: 0)!
bitmap.size = NSSize(width: width, height: height)
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
func rect(_ x: Int, _ top: Int, _ w: Int, _ h: Int, _ color: NSColor, _ r: Int = 0) {
    color.setFill()
    NSBezierPath(
        roundedRect: NSRect(x: x, y: height - top - h, width: w, height: h), xRadius: CGFloat(r),
        yRadius: CGFloat(r)
    ).fill()
}
func text(
    _ value: String, _ x: Int, _ top: Int, _ size: CGFloat, _ color: NSColor,
    _ weight: NSFont.Weight = .medium
) {
    let attributes: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight), .foregroundColor: color,
    ]
    let s = value.size(withAttributes: attributes)
    value.draw(
        at: NSPoint(x: CGFloat(x) - s.width / 2, y: CGFloat(height - top) - s.height),
        withAttributes: attributes)
}
func gray(_ v: CGFloat) -> NSColor { NSColor(white: v, alpha: 1) }
func icon(_ name: String, _ x: Int, _ top: Int, _ size: CGFloat, _ color: NSColor) {
    guard
        let base = NSImage(systemSymbolName: name, accessibilityDescription: nil)?.withSymbolConfiguration(
            .init(pointSize: size, weight: .medium))
    else {
        print("Missing", name)
        return
    }
    let img = NSImage(size: base.size)
    img.lockFocus()
    base.draw(at: .zero, from: .zero, operation: .sourceOver, fraction: 1)
    color.setFill()
    NSRect(origin: .zero, size: base.size).fill(using: .sourceIn)
    img.unlockFocus()
    img.draw(
        at: NSPoint(x: CGFloat(x) - img.size.width / 2, y: CGFloat(height - top) - img.size.height / 2),
        from: .zero, operation: .sourceOver, fraction: 1)
}
rect(0, 0, width, height, gray(0.975))
text("LIGHTSTUDIO     /     MENU BAR ICONS", 400, 17, 12, gray(0.38), .semibold)
for i in 0..<5 {
    let x = 104 + i * 148
    rect(x - 69, 51, 138, 128, .white, 15)
    icon(names[i], x, 102, 44, gray(0.1))
    text("\(i+1)   \(labels[i])", x, 145, 14, gray(0.14), .semibold)
}
text("Menu bar size", 400, 193, 12, gray(0.4))
for i in 0...1 {
    let top = 219 + i * 46
    rect(35, top, 730, 40, i == 0 ? gray(0.9) : gray(0.13), 10)
    for j in 0..<5 { icon(names[j], 104 + j * 148, top + 20, 15, i == 0 ? .black : .white) }
}
try bitmap.representation(using: .png, properties: [:])!.write(
    to: URL(fileURLWithPath: "LightStudio-icons.png"))
