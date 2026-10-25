import XCTest
@testable import AvailableTimeCore

final class ReminderTests: XCTestCase {
    var p = Preferences()
    func date(_ time: String) -> Date { ISO8601DateFormatter().date(from: "2026-10-25T\(time)+08:00")! }
    func day(_ time: String) -> DayResource {
        var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Asia/Shanghai")!
        return DayResource.resolve(at: date(time), preferences: p, calendar: c)
    }
    func testThreeHourOneHourAndPreparationExactlyOnce() {
        var m = MilestonePolicy()
        XCTAssertNil(m.evaluate(day("19:59:59"), preferences: p, canPresent: true))
        XCTAssertEqual(m.evaluate(day("20:00:00"), preferences: p, canPresent: true), .threeHours)
        XCTAssertNil(m.evaluate(day("20:00:01"), preferences: p, canPresent: true))
        XCTAssertEqual(m.evaluate(day("22:00:00"), preferences: p, canPresent: true), .oneHour)
        XCTAssertEqual(m.evaluate(day("22:30:00"), preferences: p, canPresent: true), .preparation)
        XCTAssertNil(m.evaluate(day("23:00:00"), preferences: p, canPresent: true))
    }
    func testStartupDoesNotReplayAndLedgerSurvivesRestart() throws {
        var m = MilestonePolicy()
        XCTAssertNil(m.evaluate(day("22:15:00"), preferences: p, canPresent: true))
        let saved = try JSONEncoder().encode(m.ledger)
        var restored = MilestonePolicy(ledger: try JSONDecoder().decode(MilestoneLedger.self, from: saved))
        XCTAssertNil(restored.evaluate(day("22:15:01"), preferences: p, canPresent: true))
        XCTAssertEqual(restored.evaluate(day("22:30:00"), preferences: p, canPresent: true), .preparation)
    }
    func testAwayThresholdsConsumedWithoutBurst() {
        var m = MilestonePolicy()
        _ = m.evaluate(day("19:59:00"), preferences: p, canPresent: true)
        XCTAssertNil(m.evaluate(day("22:10:00"), preferences: p, canPresent: false))
        XCTAssertNil(m.evaluate(day("22:10:01"), preferences: p, canPresent: true))
        XCTAssertEqual(m.evaluate(day("22:30:00"), preferences: p, canPresent: true), .preparation)
    }
    func testClockJumpChoosesOneAndRollbackCannotRepeat() {
        var m = MilestonePolicy(); _ = m.evaluate(day("19:00:00"), preferences: p, canPresent: true)
        XCTAssertEqual(m.evaluate(day("22:31:00"), preferences: p, canPresent: true), .preparation)
        XCTAssertNil(m.evaluate(day("19:00:00"), preferences: p, canPresent: true))
        XCTAssertNil(m.evaluate(day("22:31:00"), preferences: p, canPresent: true))
    }
    func testCoincidentPreparationProducesOneReminder() {
        p.preparationMinutes = 60
        var m = MilestonePolicy(); _ = m.evaluate(day("21:59:00"), preferences: p, canPresent: true)
        XCTAssertEqual(m.evaluate(day("22:00:00"), preferences: p, canPresent: true), .preparation)
        XCTAssertNil(m.evaluate(day("22:00:01"), preferences: p, canPresent: true))
    }
    func testReturnAfterIdleAndCooldown() {
        var r = PresencePolicy()
        XCTAssertFalse(r.update(at: date("17:00:00"), idleSeconds: 700, suspended: false, preferences: p))
        XCTAssertTrue(r.update(at: date("17:00:02"), idleSeconds: 0, suspended: false, preferences: p))
        XCTAssertFalse(r.update(at: date("17:00:03"), idleSeconds: 0, suspended: false, preferences: p))
        r.suspend(at: date("17:01:00"))
        XCTAssertFalse(r.update(at: date("17:20:00"), idleSeconds: 0, suspended: false, preferences: p))
        r.suspend(at: date("17:21:00"))
        XCTAssertTrue(r.update(at: date("17:35:00"), idleSeconds: 0, suspended: false, preferences: p))
    }
    func testShortAbsenceDisabledAndLockSuppression() {
        var r = PresencePolicy(); r.suspend(at: date("17:00:00"))
        XCTAssertFalse(r.update(at: date("17:05:00"), idleSeconds: 0, suspended: false, preferences: p))
        r.suspend(at: date("17:10:00"))
        XCTAssertFalse(r.update(at: date("17:30:00"), idleSeconds: 0, suspended: true, preferences: p))
        p.returnReminder = false
        XCTAssertFalse(r.update(at: date("17:31:00"), idleSeconds: 0, suspended: false, preferences: p))
    }
}
