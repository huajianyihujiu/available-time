import AppKit
let directory = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        let image = NSImage(size: NSSize(width: pixels, height: pixels))
        image.lockFocus()
        let unit = CGFloat(pixels) / 1024
        let transform = NSAffineTransform(); transform.scale(by: unit); transform.concat()
        NSColor(srgbRed: 0.17, green: 0.36, blue: 0.31, alpha: 1).setFill()
        NSBezierPath(roundedRect: NSRect(x: 60, y: 60, width: 904, height: 904), xRadius: 205, yRadius: 205).fill()
        NSColor.white.withAlphaComponent(0.9).setStroke()
        let battery = NSBezierPath(roundedRect: NSRect(x: 230, y: 350, width: 530, height: 324), xRadius: 56, yRadius: 56)
        battery.lineWidth = 28; battery.stroke()
        NSColor.white.withAlphaComponent(0.85).setFill()
        NSBezierPath(roundedRect: NSRect(x: 792, y: 450, width: 28, height: 124), xRadius: 14, yRadius: 14).fill()
        for x in [448, 538, 628] {
            NSColor(srgbRed: 0.72, green: 0.88, blue: 0.78, alpha: 1).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: 398, width: 64, height: 228), xRadius: 16, yRadius: 16).fill()
        }
        image.unlockFocus()
        let rep = NSBitmapImageRep(data: image.tiffRepresentation!)!
        let suffix = scale == 2 ? "@2x" : ""
        try rep.representation(using: .png, properties: [:])!.write(to: directory.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
