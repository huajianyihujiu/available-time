import AppKit
import AvailableTimeCore

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var model: AppModel!
    private var panel: PanelController!
    func applicationDidFinishLaunching(_ notification: Notification) {
        model = AppModel()
        panel = PanelController(model: model)
        model.onUpdate = { [weak self] in self?.panel.update($0) }
        model.onPrompt = { [weak self] in self?.panel.prompt($0) }
        model.start()
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--show-panel") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.panel.showManual() }
        }
        if let kind = args.first(where: { $0.hasPrefix("--preview-prompt=") }), model.isPreview,
           let reason = ReminderReason(rawValue: String(kind.dropFirst("--preview-prompt=".count))) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.panel.prompt(reason) }
        }
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        panel?.showManual(); return false
    }
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
