import Foundation

public enum ReminderReason: String, Codable {
    case returned, threeHours, oneHour, preparation, preview
    public var title: String {
        switch self {
        case .returned: return "欢迎回来"
        case .threeHours: return "今天还剩 3 小时"
        case .oneHour: return "今天还剩 1 小时"
        case .preparation: return "进入睡前准备时段"
        case .preview: return "轻提示预览"
        }
    }
    public var detail: String {
        switch self {
        case .returned: return "看看余下的时间，再安排下一件事。"
        case .threeHours: return "可以为接下来的安排留出余量。"
        case .oneHour: return "留一点时间，慢慢收尾。"
        case .preparation: return "留出休息前的准备时间。"
        case .preview: return "提示会自动收起，不打断正在做的事。"
        }
    }
}

public struct MilestoneLedger: Codable, Equatable {
    public var windowID = ""
    public var consumed: Set<String> = []
    public init() {}
}

public struct MilestonePolicy {
    public private(set) var ledger: MilestoneLedger
    private var primed = false
    public init(ledger: MilestoneLedger = MilestoneLedger()) { self.ledger = ledger }

    /// First observation and settings changes establish a baseline, never replay old alerts.
    public mutating func rebase() { primed = false }
    public mutating func evaluate(_ day: DayResource, preferences p: Preferences, canPresent: Bool) -> ReminderReason? {
        if ledger.windowID != day.windowID {
            ledger = MilestoneLedger()
            ledger.windowID = day.windowID
            primed = false
        }
        let thresholds: [(ReminderReason, Int, Bool)] = [
            (.threeHours, 180, p.threeHourReminder),
            (.oneHour, 60, p.oneHourReminder),
            (.preparation, p.preparationMinutes, p.preparationReminder)
        ]
        var crossed: [(ReminderReason, Int)] = []
        for (reason, minutes, enabled) in thresholds {
            let key = "\(reason.rawValue)-\(minutes)"
            guard !ledger.consumed.contains(key), day.remaining <= Double(minutes * 60) else { continue }
            ledger.consumed.insert(key)
            if enabled && Double(minutes * 60) < day.duration { crossed.append((reason, minutes)) }
        }
        defer { primed = true }
        guard primed, day.isAvailable, canPresent else { return nil }
        // If several thresholds passed while the clock jumped, show only the nearest one.
        // Preparation wins an equal-time tie.
        return crossed.sorted { a, b in
            a.1 == b.1 ? a.0 == .preparation : a.1 < b.1
        }.first?.0
    }
}

public struct PresencePolicy {
    public private(set) var awaySince: Date?
    public private(set) var lastNotice: Date?
    public init(lastNotice: Date? = nil) { self.lastNotice = lastNotice }
    public mutating func suspend(at now: Date) {
        awaySince = min(awaySince ?? now, now)
    }
    public mutating func update(at now: Date, idleSeconds: TimeInterval, suspended: Bool, preferences p: Preferences) -> Bool {
        let idle = idleSeconds.isFinite ? max(0, idleSeconds) : 0
        if suspended { suspend(at: now); return false }
        if idle >= Double(p.awayMinutes * 60) {
            let lastInput = now.addingTimeInterval(-idle)
            awaySince = min(awaySince ?? lastInput, lastInput)
            return false
        }
        guard idle < 3, let away = awaySince else { return false }
        awaySince = nil
        let elapsed = now.timeIntervalSince(away)
        guard p.returnReminder, elapsed >= Double(p.awayMinutes * 60),
              lastNotice.map({ now.timeIntervalSince($0) >= Double(p.returnCooldownMinutes * 60) }) ?? true
        else { return false }
        lastNotice = now
        return true
    }
}
