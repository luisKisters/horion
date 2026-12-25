import Testing
import Foundation
@testable import HorionKit

@Suite("Pulling an all-day event, days that fit")
struct AllDaySpanTests {
    let math = CalendarMath.system
    func d(_ day: Int, _ hour: Int = 0) -> Date { math.date(year: 2026, month: 10, day: day, hour: hour) }
    func pull(_ s: Date, _ e: Date, atEnd: Bool, to day: Date, allDay: Bool = true) -> [Date] {
        let r = AllDaySpan.pulled(start: s, end: e, isAllDay: allDay, atEnd: atEnd, to: day, math: math)
        return [r.start, r.end]
    }

    @Test func theLastDayFollowsThePointer() {
        #expect(pull(d(5), d(6), atEnd: true, to: d(8)) == [d(5), d(9)])
        #expect(pull(d(5), d(9), atEnd: true, to: d(6)) == [d(5), d(7)])
    }

    @Test func theFirstDayFollowsThePointer() {
        #expect(pull(d(5), d(6), atEnd: false, to: d(2)) == [d(2), d(6)])
        #expect(pull(d(2), d(6), atEnd: false, to: d(4)) == [d(4), d(6)])
    }

    @Test func oneDayAlwaysStays() {
        #expect(pull(d(5), d(8), atEnd: true, to: d(1)) == [d(5), d(6)])
        #expect(pull(d(5), d(8), atEnd: false, to: d(20)) == [d(7), d(8)])
    }

    @Test func anEventWithTimesKeepsThemAndStaysInTheLane() {
        #expect(pull(d(5, 18), d(7, 9), atEnd: true, to: d(9), allDay: false) == [d(5, 18), d(9, 9)])
        #expect(pull(d(5, 18), d(7, 9), atEnd: true, to: d(5), allDay: false) == [d(5, 18), d(7, 9)])
        #expect(pull(d(5, 18), d(7, 9), atEnd: false, to: d(7), allDay: false) == [d(5, 18), d(7, 9)])
    }

    @Test func aChangeOfTheClocksIsNoExtraDay() {
        let berlin = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!)
        let s = berlin.date(year: 2026, month: 10, day: 24)
        let r = AllDaySpan.pulled(start: s, end: berlin.addDays(s, 1), isAllDay: true, atEnd: true, to: berlin.addDays(s, 2), math: berlin)
        #expect(r.end == berlin.date(year: 2026, month: 10, day: 27))
    }

    @Test func aNarrowWindowShowsAsManyDaysAsFit() {
        #expect(DayRoom.days(9, in: 1000) == 9)
        #expect(DayRoom.days(9, in: 640) == 8 && DayRoom.days(9, in: 639) == 7)
        #expect(DayRoom.days(3, in: 639) == 3)
        #expect(DayRoom.days(5, in: 10) == 2 && DayRoom.days(9, in: .infinity) == 9)
    }

    @Test func theMenuListsOneNumberOfDaysAndFindsAll() {
        #expect(CommandRegistry.matching("", hasSelection: false).filter { $0.id.days > 0 }.map(\.title) == ["Show 3 days"])
        #expect(CommandRegistry.matching("5 days", hasSelection: false).first?.id == .days5)
        #expect(CommandRegistry.all.filter { $0.id.days > 0 }.allSatisfy { $0.keys == ["\($0.id.days)"] })
    }
}
