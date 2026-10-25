import AppKit
import QuartzCore
import AvailableTimeCore

private final class PassivePanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class TopLineController {
    private var windows: [UInt32: NSPanel] = [:]
    private let tint = NSColor(srgbRed: 0.39, green: 0.69, blue: 0.59, alpha: 0.85)

    func update(_ day: DayResource, preferences: Preferences, suspended: Bool) {
        guard preferences.showTopLine, day.isAvailable, !suspended else { hide(); return }
        let ids = Set(NSScreen.screens.map { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0 })
        for id in Array(windows.keys) where !ids.contains(id) { windows.removeValue(forKey: id)?.close() }
        for screen in NSScreen.screens {
            let id = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
            let panel: NSPanel
            if let existing = windows[id] { panel = existing }
            else {
                panel = PassivePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
                panel.title = "余时顶部进度线"
                panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = false
                panel.ignoresMouseEvents = true; panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
                panel.level = .statusBar
                panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle, .canJoinAllApplications]
                let view = NSView(); view.wantsLayer = true
                let track = CALayer(); track.backgroundColor = tint.withAlphaComponent(0.10).cgColor
                let remaining = CALayer(); remaining.backgroundColor = tint.cgColor
                view.layer?.addSublayer(track); view.layer?.addSublayer(remaining)
                panel.contentView = view; windows[id] = panel
            }
            let scale = screen.backingScaleFactor
            let height = max(1 / scale, preferences.lineThickness)
            let inset = max(NSStatusBar.system.thickness, screen.safeAreaInsets.top)
            let frame = NSRect(x: screen.frame.minX, y: screen.frame.maxY - inset - height, width: screen.frame.width, height: height)
            if panel.frame != frame { panel.setFrame(frame, display: false) }
            let fillWidth = (frame.width * day.fraction * scale).rounded() / scale
            // Left edge moves right; the right edge stays anchored to the end of the day.
            let fillFrame = NSRect(x: frame.width - fillWidth, y: 0, width: fillWidth, height: height)
            CATransaction.begin(); CATransaction.setDisableActions(true)
            panel.contentView?.layer?.sublayers?[0].frame = NSRect(origin: .zero, size: frame.size)
            panel.contentView?.layer?.sublayers?[1].frame = fillFrame
            CATransaction.commit()
            if !panel.isVisible { panel.orderFrontRegardless() }
        }
    }
    func hide() { for window in windows.values { window.orderOut(nil) } }
}
