import Testing
import Foundation
@testable import HorionKit

/// HORION-41: clock-change days and week numbers. In Berlin the clocks go back on 25 Oct 2026 (03:00 becomes 02:00).
@Suite("Clock changes and week numbers")
struct ClockChangeTests {
    @Test func wallClockShiftOnTheLongDay() {
        let one = d(2026, 10, 25, 1)
        #expect(berlin.shift(one, days: 0, minutes: 120) == d(2026, 10, 25, 3))   // elapsed time gives 02:00
        #expect(berlin.shift(one, days: 1, minutes: 60) == d(2026, 10, 26, 2))
        #expect(berlin.shift(one, days: 0, minutes: 0) == one)
        let imported = d(2026, 10, 20, 9).addingTimeInterval(45)
        #expect(berlin.shift(imported, days: 1, minutes: 30) == d(2026, 10, 21, 9, 30).addingTimeInterval(45))   // seconds stay
    }

    @Test func weekNumberCountsTheRowByItsMonday() {
        let sunday = CalendarMath(timeZone: berlin.timeZone, firstWeekday: 1)
        // Sun 4 Oct 2026 starts a Sunday row; its Monday 5 Oct is ISO week 41 (the Sunday alone is week 40).
        #expect(sunday.weekNumber(d(2026, 10, 4)) == 41)
        #expect(sunday.weekNumber(d(2026, 10, 10)) == 41)
        #expect(berlin.weekNumber(d(2026, 10, 4)) == 40)
        #expect(berlin.weekNumber(d(2026, 10, 5)) == 41)
    }

    @Test func goToWeekUsesTheCalendarYearInEarlyJanuary() {
        let jan2 = d(2027, 1, 2, 12)                   // Saturday, still ISO week 53 of 2026
        #expect(GoToDateParser.parse("w10", now: jan2, math: berlin) == d(2027, 3, 8))
        #expect(GoToDateParser.parse("w53", now: jan2, math: berlin) == d(2026, 12, 28))   // this week
        let dec30 = d(2025, 12, 30, 12)                 // Tuesday, already ISO week 1 of 2026
        #expect(GoToDateParser.parse("w1", now: dec30, math: berlin) == d(2025, 12, 29))   // this week
    }

    @Test func goToWeekRefusesAWeekTheYearDoesNotHave() {
        #expect(GoToDateParser.parse("w53", now: d(2027, 3, 15), math: berlin) == nil)   // 2027 has 52 weeks
        #expect(GoToDateParser.parse("w53", now: d(2026, 3, 15), math: berlin) == d(2026, 12, 28))
    }

    @Test func menuBarCountdownInTheRepeatedHour() {
        let fmt = Fmt(math: berlin)
        let first = d(2026, 10, 25, 1).addingTimeInterval(90 * 60)   // the first 02:30 (02:30 alone is ambiguous)
        let now = first.addingTimeInterval(3600 + 20)    // the second 02:30, after the clocks went back
        let start = first.addingTimeInterval(90 * 60)    // 03:00
        let e = CalendarEvent(id: "a", calendarID: "c", title: "Late", start: start, end: start.addingTimeInterval(3600))
        let m = MenuBarMenu.build(events: [e], now: now, fmt: fmt) { _ in "#5C88E4" }
        #expect(m.focus?.text == "in 30 min")
    }

    @Test func multiDayIsDecidedByTheWallClock() {
        let day = d(2026, 10, 25)
        let long = CalendarEvent(id: "a", calendarID: "c", title: "Long", start: day, end: d(2026, 10, 25, 23, 30))   // 24.5 h elapsed
        #expect(!RangeLayoutBuilder.isMultiDay(long, math: berlin))
        let full = CalendarEvent(id: "b", calendarID: "c", title: "Full", start: day, end: d(2026, 10, 26))
        #expect(RangeLayoutBuilder.isMultiDay(full, math: berlin))
        let layout = RangeLayoutBuilder.build(events: [long], days: [day], math: berlin)
        #expect(layout.timedCount == 1 && layout.allDayEvents.isEmpty)
    }
}
