import Foundation

public struct Preferences: Codable, Equatable {
    public var wakeMinutes = 8 * 60
    public var sleepMinutes = 23 * 60
    public var preparationMinutes = 30
    public var showTopLine = true
    public var lineThickness = 2.0
    public var returnReminder = true
    public var awayMinutes = 10
    public var returnCooldownMinutes = 30
    public var threeHourReminder = true
    public var oneHourReminder = true
    public var preparationReminder = true
    public init() {}

    public var isValid: Bool {
        (0..<1440).contains(wakeMinutes) && (0..<1440).contains(sleepMinutes)
        && wakeMinutes != sleepMinutes && (5...120).contains(preparationMinutes)
        && (1...120).contains(awayMinutes) && (10...120).contains(returnCooldownMinutes)
        && (0.5...6).contains(lineThickness) && lineThickness.isFinite
    }
    public var scheduleKey: String { "\(wakeMinutes)-\(sleepMinutes)" }
}

public struct TimeBlock: Equatable {
    public let start: Date
    public let end: Date
    public let remainingFraction: Double
}

public struct DayResource {
    public let start: Date
    public let end: Date
    public let nextStart: Date
    public let now: Date
    public let preparationMinutes: Int

    public var duration: TimeInterval { end.timeIntervalSince(start) }
    public var isAvailable: Bool { now >= start && now < end }
    public var remaining: TimeInterval { isAvailable ? end.timeIntervalSince(now) : 0 }
    public var fraction: Double { min(1, max(0, remaining / max(1, duration))) }
    public var isPreparing: Bool { isAvailable && remaining <= Double(preparationMinutes * 60) }
    public var windowID: String { "\(Int(start.timeIntervalSince1970))-\(Int(end.timeIntervalSince1970))" }
    public var minutesRemaining: Int { max(0, Int(ceil(remaining / 60))) }
    public var compactLabel: String {
        guard isAvailable else { return "休息" }
        let h = minutesRemaining / 60, m = minutesRemaining % 60
        return h > 0 ? String(format: "%dh%02dm", h, m) : "\(m)m"
    }
    public var durationLabel: String {
        guard isAvailable else { return "休息时段" }
        let h = minutesRemaining / 60, m = minutesRemaining % 60
        if h == 0 { return "\(m) 分钟" }
        if m == 0 { return "\(h) 小时" }
        return "\(h) 小时 \(m) 分钟"
    }
    public var blocks: [TimeBlock] {
        var result: [TimeBlock] = []
        var cursor = start
        while cursor < end {
            let limit = min(cursor.addingTimeInterval(1800), end)
            let remaining = isAvailable ? max(0, limit.timeIntervalSince(max(cursor, now))) : 0
            result.append(TimeBlock(start: cursor, end: limit, remainingFraction: min(1, remaining / limit.timeIntervalSince(cursor))))
            cursor = limit
        }
        return result
    }

    /// The most recent waking boundary owns the day, including its following rest period.
    /// Calendar operations preserve wall-clock schedules across DST and midnight.
    public static func resolve(at now: Date, preferences p: Preferences, calendar: Calendar = .current) -> DayResource {
        let today = calendar.startOfDay(for: now)
        func wallTime(_ minutes: Int, on day: Date) -> Date {
            calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day) ?? day
        }
        let todayWake = wallTime(p.wakeMinutes, on: today)
        let day = now < todayWake ? calendar.date(byAdding: .day, value: -1, to: today)! : today
        let start = wallTime(p.wakeMinutes, on: day)
        let sleepDay = p.sleepMinutes <= p.wakeMinutes ? calendar.date(byAdding: .day, value: 1, to: day)! : day
        let end = wallTime(p.sleepMinutes, on: sleepDay)
        let followingDay = calendar.date(byAdding: .day, value: 1, to: day)!
        return DayResource(start: start, end: end, nextStart: wallTime(p.wakeMinutes, on: followingDay), now: now, preparationMinutes: p.preparationMinutes)
    }
}
