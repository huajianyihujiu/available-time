import AppKit
import AvailableTimeCore

enum BatteryImage {
    static func make(_ day: DayResource) -> NSImage {
        let image = NSImage(size: NSSize(width: 68, height: 20), flipped: false) { _ in
            let body = NSRect(x: 1, y: 2.5, width: 62, height: 15)
            NSColor.black.withAlphaComponent(0.65).setStroke()
            let outline = NSBezierPath(roundedRect: body, xRadius: 3, yRadius: 3)
            outline.lineWidth = 1; outline.stroke()
            NSColor.black.withAlphaComponent(0.65).setFill()
            NSBezierPath(roundedRect: NSRect(x: 64.5, y: 7, width: 2, height: 6), xRadius: 1, yRadius: 1).fill()
            let interior = body.insetBy(dx: 2, dy: 2)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: interior, xRadius: 1, yRadius: 1).addClip()
            NSColor.black.withAlphaComponent(0.22).setFill()
            NSRect(x: interior.maxX - interior.width * day.fraction, y: interior.minY, width: interior.width * day.fraction, height: interior.height).fill()
            NSGraphicsContext.restoreGraphicsState()
            let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedSystemFont(ofSize: 10.5, weight: .medium), .foregroundColor: NSColor.black]
            let text = day.compactLabel as NSString
            let size = text.size(withAttributes: attributes)
            text.draw(at: NSPoint(x: body.midX - size.width / 2, y: 10 - size.height / 2), withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = day.isAvailable ? "剩余可用时间 \(day.durationLabel)" : "休息时段"
        return image
    }
}
