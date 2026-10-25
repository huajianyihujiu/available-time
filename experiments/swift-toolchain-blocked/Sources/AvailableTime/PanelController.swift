import AppKit
import SwiftUI
import AvailableTimeCore

private final class ResourcePanel: NSPanel {
    var acceptsKeyboard = false
    override var canBecomeKey: Bool { acceptsKeyboard }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PanelController: NSObject {
    private let model: AppModel
    private let item: NSStatusItem
    private let panel: ResourcePanel
    private let line = TopLineController()
    private var autoClose: Timer?
    private var automatic = false
    private var hovered = false
    private var monitors: [Any] = []
    private var lastBatteryKey = ""

    init(model: AppModel) {
        self.model = model
        item = NSStatusBar.system.statusItem(withLength: 72)
        panel = ResourcePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        super.init()
        panel.title = "余时 · 可用时间"
        panel.backgroundColor = .clear; panel.isOpaque = false; panel.hasShadow = true
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle, .canJoinAllApplications]
        item.button?.target = self; item.button?.action = #selector(toggle)
        item.button?.setAccessibilityLabel("余时，点击查看剩余可用时间")
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            Task { @MainActor in self?.dismissIfOutside() }
        }) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown], handler: { [weak self] event in
            if event.type == .keyDown && event.keyCode == 53 {
                self?.close(); return nil
            }
            if event.type != .keyDown { self?.dismissIfOutside() }
            return event
        }) { monitors.append(local) }
    }

    func update(_ day: DayResource) {
        let key = "\(day.compactLabel)-\(Int(day.fraction * 58))"
        if key != lastBatteryKey {
            item.button?.image = BatteryImage.make(day)
            item.button?.toolTip = day.isAvailable ? "余时 · 剩余 \(day.durationLabel) · \(Style.time(day.end)) 入睡" : "余时 · 休息时段 · \(Style.time(day.nextStart)) 开始"
            item.button?.setAccessibilityLabel(item.button?.toolTip ?? "余时")
            lastBatteryKey = key
        }
        line.update(day, preferences: model.preferences, suspended: model.suspended)
        if model.suspended { close() }
    }

    @objc func toggle() {
        if panel.isVisible {
            if automatic { showManual() } else { close() }
        } else { showManual() }
    }

    func showManual() {
        automatic = false; autoClose?.invalidate()
        model.reason = nil; model.editing = false
        present()
        panel.acceptsKeyboard = true
        panel.makeKeyAndOrderFront(nil)
        model.logger.info("panel manual-open")
    }

    func prompt(_ reason: ReminderReason) {
        guard !model.suspended, !model.editing, !panel.isVisible || automatic else { return }
        automatic = true
        model.reason = reason
        panel.acceptsKeyboard = false
        present()
        scheduleClose()
        model.logger.info("panel auto-open reason=\(reason.rawValue, privacy: .public)")
    }

    private func showSettings() {
        automatic = false; autoClose?.invalidate(); model.reason = nil; model.editing = true
        panel.acceptsKeyboard = true
        present(); panel.makeKeyAndOrderFront(nil)
    }

    private func previewReminder() {
        close()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in self?.prompt(.preview) }
    }

    private func present() {
        let root: AnyView
        if model.editing {
            root = AnyView(PreferencesView(model: model, draft: model.preferences, done: { [weak self] in self?.showManual() }, preview: { [weak self] in self?.previewReminder() }))
        } else {
            root = AnyView(ResourceView(model: model, close: { [weak self] in self?.close() }, settings: { [weak self] in self?.showSettings() }, preview: { [weak self] in self?.previewReminder() }, hovering: { [weak self] in self?.hovered = $0 }))
        }
        let view = NSHostingView(rootView: root)
        let size = view.fittingSize
        panel.contentView = view
        panel.setContentSize(size)
        let anchor = item.button.flatMap { button -> NSRect? in
            button.window?.convertToScreen(button.convert(button.bounds, to: nil))
        }
        let screen = item.button?.window?.screen ?? NSScreen.main ?? NSScreen.screens.first
        if let visible = screen?.visibleFrame {
            let x = min(visible.maxX - size.width - 8, max(visible.minX + 8, (anchor?.midX ?? visible.maxX) - size.width / 2))
            let top = min(anchor?.minY ?? visible.maxY, visible.maxY) - 8
            panel.setFrameOrigin(NSPoint(x: x, y: max(visible.minY + 8, top - size.height)))
        }
        panel.orderFrontRegardless()
    }

    private func scheduleClose() {
        autoClose?.invalidate()
        autoClose = Timer.scheduledTimer(withTimeInterval: 8, repeats: false) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.automatic else { return }
                if self.hovered { self.scheduleClose() } else { self.close() }
            }
        }
    }

    private func dismissIfOutside() {
        guard panel.isVisible else { return }
        let point = NSEvent.mouseLocation
        if panel.frame.contains(point) { return }
        if let button = item.button, let frame = button.window?.convertToScreen(button.convert(button.bounds, to: nil)), frame.contains(point) { return }
        close()
    }

    func close() {
        if panel.isVisible { model.logger.info("panel closed") }
        autoClose?.invalidate(); automatic = false; hovered = false
        panel.orderOut(nil); model.reason = nil; model.editing = false
    }
}
