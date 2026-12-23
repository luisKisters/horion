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

    @Test func aSeriesThatBecomesAllDayStartsAtMidnightAlsoAfterTheClocksChanged() {
        let berlin = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!)
        func at(_ m: Int, _ d: Int, _ h: Int = 0) -> Date { berlin.date(year: 2026, month: m, day: d, hour: h) }
        func ev(_ s: Date, _ e: Date, _ allDay: Bool) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: e, isAllDay: allDay) }
        let timed = ev(at(11, 3, 10), at(11, 3, 11), false), day = ev(at(11, 4), at(11, 5), true)
        #expect(SeriesShift.first(at(10, 6, 10), allDay: false, old: timed, new: day, math: berlin) == (at(10, 7), at(10, 8)))
        #expect(SeriesShift.first(at(10, 7), allDay: true, old: day, new: timed, math: berlin) == (at(10, 6, 10), at(10, 6, 11)))
        #expect(SeriesShift.first(at(10, 6, 10), allDay: false, old: timed, new: ev(at(11, 3, 12), at(11, 3, 14), false), math: berlin) == (at(10, 6, 12), at(10, 6, 14)))
        // the clocks go back on 25 October; the series began before
        let sat = ev(at(10, 24, 10), at(10, 24, 11), false), sun = ev(at(10, 25, 10), at(10, 25, 11), false)
        #expect(SeriesShift.first(at(10, 3, 10), allDay: false, old: sat, new: sun, math: berlin) == (at(10, 4, 10), at(10, 4, 11)))
        #expect(SeriesShift.first(at(10, 7), allDay: true, old: timed, new: ev(at(11, 3, 11), at(11, 3, 12), false), math: berlin) == (at(10, 7, 11), at(10, 7, 12)))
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
