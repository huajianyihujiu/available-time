import XCTest
@testable import AvailableTimeCore

final class ResourceTests: XCTestCase {
    var cal: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!; return c }
    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    func day(_ stamp: String, _ p: Preferences = Preferences()) -> DayResource {
        DayResource.resolve(at: date(stamp), preferences: p, calendar: cal)
    }
    func testDefaultResourceAndBlocks() {
        let s = day("2026-10-25T17:20:00+08:00")
        XCTAssertEqual(s.duration, 15 * 3600)
        XCTAssertEqual(s.remaining, 5 * 3600 + 40 * 60)
        XCTAssertEqual(s.fraction, 340.0 / 900, accuracy: 0.000001)
        XCTAssertEqual(s.compactLabel, "5h40m")
        XCTAssertEqual(s.blocks.count, 30)
        XCTAssertEqual(s.blocks[18].remainingFraction, 1.0 / 3, accuracy: 0.000001)
        XCTAssertEqual(s.blocks[19].remainingFraction, 1)
        XCTAssertEqual(s.blocks[17].remainingFraction, 0)
    }
    func testWakeSleepAndMidnightBoundaries() {
        for stamp in ["2026-10-25T00:00:00+08:00", "2026-10-25T07:59:59+08:00", "2026-10-25T23:00:00+08:00"] {
            let s = day(stamp)
            XCTAssertFalse(s.isAvailable, stamp)
            XCTAssertEqual(s.remaining, 0, stamp)
            XCTAssertEqual(s.fraction, 0, stamp)
            XCTAssertTrue(s.blocks.allSatisfy { $0.remainingFraction == 0 })
        }
        XCTAssertEqual(day("2026-10-25T08:00:00+08:00").fraction, 1)
        XCTAssertEqual(day("2026-10-26T08:00:00+08:00").fraction, 1)
        XCTAssertEqual(day("2026-10-25T22:59:59+08:00").compactLabel, "1m")
    }
    func testOvernightSchedule() {
        var p = Preferences(); p.wakeMinutes = 10 * 60; p.sleepMinutes = 2 * 60
        let s = day("2026-10-26T01:00:00+08:00", p)
        XCTAssertEqual(s.start, date("2026-10-25T10:00:00+08:00"))
        XCTAssertEqual(s.remaining, 3600)
        XCTAssertEqual(s.duration, 16 * 3600)
        XCTAssertFalse(day("2026-10-26T03:00:00+08:00", p).isAvailable)
    }
    func testCalendarDSTAndPartialLastBlock() {
        var c = cal; c.timeZone = TimeZone(identifier: "America/New_York")!
        var p = Preferences(); p.wakeMinutes = 60; p.sleepMinutes = 4 * 60
        let s = DayResource.resolve(at: date("2026-03-08T03:00:00-04:00"), preferences: p, calendar: c)
        XCTAssertEqual(s.duration, 2 * 3600)
        XCTAssertEqual(s.remaining, 3600)
        p = Preferences(); p.sleepMinutes = 23 * 60 + 10
        let last = day("2026-10-25T23:05:00+08:00", p).blocks.last!
        XCTAssertEqual(last.end.timeIntervalSince(last.start), 600)
        XCTAssertEqual(last.remainingFraction, 0.5)
    }
    func testPreparationAndValidation() {
        XCTAssertFalse(day("2026-10-25T22:29:59+08:00").isPreparing)
        XCTAssertTrue(day("2026-10-25T22:30:00+08:00").isPreparing)
        var p = Preferences(); XCTAssertTrue(p.isValid)
        p.sleepMinutes = p.wakeMinutes; XCTAssertFalse(p.isValid)
    }
    func testSleepOrRelaunchNeverPausesTime() {
        let a = day("2026-10-25T17:20:00+08:00")
        let b = day("2026-10-25T20:20:00+08:00")
        XCTAssertEqual(a.remaining - b.remaining, 3 * 3600)
        XCTAssertEqual(b.duration, a.duration)
    }
}
