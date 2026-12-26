import XCTest
@testable import MerlinShared

final class ReminderTests: XCTestCase {

    private var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "Europe/Berlin")!
        return c
    }()

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour))!
    }

    private func choices(_ now: Date) -> [QuickReminder: Date] {
        Dictionary(uniqueKeysWithValues: QuickReminder.choices(ReminderTimes(), now: now, calendar: calendar)
            .map { ($0.kind, $0.date) })
    }

    func testFridayNoonOffersAllFour() {
        // 25.12.2026 ist ein Freitag.
        let result = choices(at(25, 12))
        XCTAssertEqual(result[.tonight], at(25, 18))
        XCTAssertEqual(result[.tomorrow], at(26, 9))
        XCTAssertEqual(result[.weekend], at(26, 10))
        XCTAssertEqual(result[.nextWeek], at(28, 9))
    }

    func testSaturdayEvening() {
        let result = choices(at(26, 19))
        XCTAssertNil(result[.tonight])
        XCTAssertEqual(result[.weekend], at(33, 10))
    }

    func testMondayJumpsToTheFollowingMonday() {
        XCTAssertEqual(choices(at(28, 8))[.nextWeek], at(35, 9))
    }

    func testSettingsKeepDefaultsForMissingValues() {
        let times = ReminderTimes(settings: ["reminderEveningTime": "20:15"])
        XCTAssertEqual(times.evening, "20:15")
        XCTAssertEqual(times.morning, "09:00")
    }

    func testExpiresOneHourAfterItsTime() {
        let now = at(25, 12)
        XCTAssertFalse(ReminderNotification.isExpired(now.addingTimeInterval(-3599), now: now))
        XCTAssertTrue(ReminderNotification.isExpired(now.addingTimeInterval(-3600), now: now))
    }
}
