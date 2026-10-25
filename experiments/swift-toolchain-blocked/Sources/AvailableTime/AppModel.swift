import AppKit
import Combine
import OSLog
import AvailableTimeCore

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var preferences: Preferences
    @Published private(set) var day: DayResource
    @Published var reason: ReminderReason?
    @Published var editing = false
    let isPreview: Bool
    let defaults: UserDefaults
    let logger = Logger(subsystem: "com.lishangrong.availabletime", category: "lifecycle")
    var onUpdate: ((DayResource) -> Void)?
    var onPrompt: ((ReminderReason) -> Void)?
    private var milestones: MilestonePolicy
    private var presence: PresencePolicy
    private var timer: Timer?
    private var locked = false
    private var displaysAsleep = false
    private var sessionInactive = false
    private let previewDate: Date?
    private var subscriptions: [NSObjectProtocol] = []
    private let diagnosticPath: String?
    private var lastDiagnostic = Date.distantPast
    var suspended: Bool { locked || displaysAsleep || sessionInactive }
    var clock: Date { previewDate ?? Date() }

    init() {
        let args = ProcessInfo.processInfo.arguments
        previewDate = args.first(where: { $0.hasPrefix("--preview-clock=") })
            .flatMap { ISO8601DateFormatter().date(from: String($0.dropFirst("--preview-clock=".count))) }
        isPreview = previewDate != nil
        diagnosticPath = args.first(where: { $0.hasPrefix("--diagnostics=") })
            .map { String($0.dropFirst("--diagnostics=".count)) }
        defaults = UserDefaults(suiteName: isPreview ? "com.lishangrong.availabletime.preview" : "com.lishangrong.availabletime")!
        let decoded = defaults.data(forKey: "preferences.v1").flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        preferences = decoded?.isValid == true ? decoded! : Preferences()
        day = DayResource.resolve(at: previewDate ?? Date(), preferences: preferences)
        let ledger = defaults.data(forKey: "milestones.v1").flatMap { try? JSONDecoder().decode(MilestoneLedger.self, from: $0) } ?? MilestoneLedger()
        milestones = MilestonePolicy(ledger: ledger)
        presence = PresencePolicy(lastNotice: defaults.object(forKey: "lastReturnNotice") as? Date)
    }

    func start() {
        _ = milestones.evaluate(day, preferences: preferences, canPresent: false)
        watch(NSWorkspace.screensDidSleepNotification) { [weak self] in self?.displaysAsleep = true; self?.depart() }
        watch(NSWorkspace.screensDidWakeNotification) { [weak self] in self?.displaysAsleep = false; self?.tick() }
        watch(NSWorkspace.willSleepNotification) { [weak self] in self?.displaysAsleep = true; self?.depart() }
        watch(NSWorkspace.didWakeNotification) { [weak self] in self?.displaysAsleep = false; self?.tick() }
        watch(NSWorkspace.sessionDidResignActiveNotification) { [weak self] in self?.sessionInactive = true; self?.depart() }
        watch(NSWorkspace.sessionDidBecomeActiveNotification) { [weak self] in self?.sessionInactive = false; self?.tick() }
        let distributed = DistributedNotificationCenter.default()
        subscriptions.append(distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.locked = true; self?.depart() }
        })
        subscriptions.append(distributed.addObserver(forName: NSNotification.Name("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.locked = false; self?.tick() }
        })
        timer = Timer(timeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        timer?.tolerance = 0.3
        RunLoop.main.add(timer!, forMode: .common)
        tick(force: true)
        logger.info("started preview=\(self.isPreview, privacy: .public)")
    }

    private func watch(_ name: NSNotification.Name, action: @escaping @MainActor () -> Void) {
        subscriptions.append(NSWorkspace.shared.notificationCenter.addObserver(forName: name, object: nil, queue: .main) { _ in
            Task { @MainActor in action() }
        })
    }

    private func depart() {
        presence.suspend(at: clock)
        logger.info("presence suspended")
        onUpdate?(DayResource.resolve(at: clock, preferences: preferences))
    }

    func tick(force: Bool = false) {
        let now = clock
        let current = DayResource.resolve(at: now, preferences: preferences)
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: UInt32.max)!)
        var presenceSettings = preferences
        presenceSettings.returnReminder = preferences.returnReminder && current.isAvailable && !isPreview
        let returned = presence.update(at: now, idleSeconds: idle, suspended: suspended, preferences: presenceSettings)
        let canPresent = !suspended && idle < Double(preferences.awayMinutes * 60) && !editing && !isPreview
        let oldLedger = milestones.ledger
        let milestone = milestones.evaluate(current, preferences: preferences, canPresent: canPresent)
        if milestones.ledger != oldLedger, let data = try? JSONEncoder().encode(milestones.ledger) {
            defaults.set(data, forKey: "milestones.v1")
        }
        if force || current.minutesRemaining != day.minutesRemaining || current.windowID != day.windowID || current.isAvailable != day.isAvailable || current.isPreparing != day.isPreparing {
            day = current
        }
        onUpdate?(current)
        if returned { defaults.set(presence.lastNotice, forKey: "lastReturnNotice") }
        if canPresent, let prompt = milestone ?? (returned ? .returned : nil) {
            logger.info("reminder \(prompt.rawValue, privacy: .public)")
            onPrompt?(prompt)
        }
        if diagnosticPath != nil && (force || Date().timeIntervalSince(lastDiagnostic) > 10) {
            writeDiagnostic(current, idle: idle)
            lastDiagnostic = Date()
        }
    }

    func save(_ updated: Preferences) {
        guard updated.isValid else { return }
        preferences = updated
        if let data = try? JSONEncoder().encode(updated) { defaults.set(data, forKey: "preferences.v1") }
        milestones.rebase()
        logger.info("preferences saved")
        tick(force: true)
    }

    private func writeDiagnostic(_ resource: DayResource, idle: Double) {
        guard let diagnosticPath else { return }
        let data: [String: Any] = [
            "version": "1.0.0", "preview": isPreview, "clock": ISO8601DateFormatter().string(from: resource.now),
            "remainingSeconds": resource.remaining, "fraction": resource.fraction,
            "label": resource.compactLabel, "blockCount": resource.blocks.count,
            "suspended": suspended, "idleSeconds": idle.isFinite ? idle : 0,
            "lineEnabled": preferences.showTopLine, "wakeMinutes": preferences.wakeMinutes,
            "sleepMinutes": preferences.sleepMinutes, "preparationMinutes": preferences.preparationMinutes
        ]
        if let bytes = try? JSONSerialization.data(withJSONObject: data, options: [.prettyPrinted, .sortedKeys]) {
            try? bytes.write(to: URL(fileURLWithPath: diagnosticPath), options: .atomic)
        }
    }
}
