import Testing
import Foundation
@testable import HorionKit

@Suite("Free times as text")
struct FreeTimesTests {
    let math = CalendarMath()
    var fmt: Fmt { Fmt(math: math) }
    /// Monday 5 January 2026, 00:00.
    var monday: Date { math.date(year: 2026, month: 1, day: 5) }
    func at(_ day: Int, _ h: Int, _ m: Int = 0) -> Date { math.date(on: math.addDays(monday, day), minutes: h * 60 + m) }
    func event(_ s: Date, _ e: Date, allDay: Bool = false, _ status: ResponseStatus = .confirmed, _ a: Availability = .busy) -> CalendarEvent {
        CalendarEvent(calendarID: "c", title: "x", start: s, end: e, isAllDay: allDay, status: status, availability: a)
    }
    func text(_ days: Range<Int>, _ events: [CalendarEvent], now: Date? = nil) -> [String] {
        FreeTimes.lines(days.map { math.addDays(monday, $0) }, events: events, now: now ?? monday, fmt: fmt)
    }

    @Test func gapsBetweenEventsAndAFreeDay() {
        #expect(text(0..<2, [event(at(0, 11), at(0, 14)), event(at(0, 17), at(0, 19))])
            == ["Mon 5 Jan: 09:00\u{2013}11:00, 14:00\u{2013}17:00", "Tue 6 Jan: 09:00\u{2013}18:00"])
    }

    @Test func onlyWhatBlocksTimeCounts() {
        let s = at(0, 10), e = at(0, 12), all = ["Mon 5 Jan: 09:00\u{2013}18:00"], cut = ["Mon 5 Jan: 09:00\u{2013}10:00, 12:00\u{2013}18:00"]
        #expect(text(0..<1, [event(s, e, .tentative)]) == cut)
        #expect(text(0..<1, [event(s, e, .declined)]) == all && text(0..<1, [event(s, e, .needsAction)]) == all)
        #expect(text(0..<1, [event(s, e, .confirmed, .free)]) == all)
        var mine = event(s, e, .needsAction)
        mine.attendees = [Attendee(email: "me@example.com", isOrganizer: true, isMe: true)]
        #expect(text(0..<1, [mine]) == cut)
        mine.status = .declined
        #expect(text(0..<1, [mine]) == all)
        #expect(text(0..<1, [event(s, s)]) == all)      // no length
    }

    @Test func overlapsAndShortGaps() {
        // a long event with a short one inside it; then 29 minutes and 30 minutes
        let list = [event(at(0, 9), at(0, 13)), event(at(0, 10), at(0, 11)), event(at(0, 13, 29), at(0, 15)), event(at(0, 15, 30), at(0, 18))]
        #expect(text(0..<1, list) == ["Mon 5 Jan: 15:00\u{2013}15:30"])
    }

    @Test func allDayAndOverMidnight() {
        #expect(text(0..<3, [event(at(0, 0), at(2, 0), allDay: true)]) == ["Wed 7 Jan: 09:00\u{2013}18:00"])
        #expect(text(0..<1, [event(at(0, 0), at(1, 0), allDay: true, .confirmed, .free)]) == ["Mon 5 Jan: 09:00\u{2013}18:00"])
        #expect(text(0..<2, [event(at(0, 16), at(1, 10))]) == ["Mon 5 Jan: 09:00\u{2013}16:00", "Tue 6 Jan: 10:00\u{2013}18:00"])
    }

    @Test func todayStartsAtTheNextQuarterAndPastDaysAreOut() {
        #expect(text(0..<2, [], now: at(1, 13, 7)) == ["Tue 6 Jan: 13:15\u{2013}18:00"])
        #expect(text(1..<2, [], now: at(1, 13, 15)) == ["Tue 6 Jan: 13:15\u{2013}18:00"])
        #expect(text(1..<2, [], now: at(1, 13, 15).addingTimeInterval(5)) == ["Tue 6 Jan: 13:30\u{2013}18:00"])
        #expect(text(1..<2, [], now: at(1, 6)) == ["Tue 6 Jan: 09:00\u{2013}18:00"])
        #expect(text(1..<2, [], now: at(1, 17, 40)).isEmpty)
    }

    @Test func theWeekendOnlyWhenNothingElseIsFree() {
        #expect(text(4..<7, []) == ["Fri 9 Jan: 09:00\u{2013}18:00"])
        #expect(text(4..<7, [], now: at(4, 18)) == ["Sat 10 Jan: 09:00\u{2013}18:00", "Sun 11 Jan: 09:00\u{2013}18:00"])
    }

    @Test func wallClockOnTheDayOfAClockChange() {
        let d = math.date(year: 2026, month: 3, day: 29)      // a Sunday, 23 hours
        let e = event(math.date(on: d, minutes: 600), math.date(on: d, minutes: 660))
        #expect(FreeTimes.lines([d], events: [e], now: d, fmt: fmt) == ["Sun 29 Mar: 09:00\u{2013}10:00, 11:00\u{2013}18:00"])
    }

    @Test func twelveHourClock() {
        #expect(FreeTimes.lines([monday], events: [], now: monday, fmt: Fmt(math: math, use24h: false)) == ["Mon 5 Jan: 9:00 AM\u{2013}6:00 PM"])
    }
}
