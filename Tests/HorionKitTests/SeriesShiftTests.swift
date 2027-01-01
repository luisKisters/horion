import Testing
import Foundation
@testable import HorionKit

/// HORION-82: "All events" after one occurrence went to another day.
@Suite("Moving a series")
struct SeriesShiftTests {
    let berlin = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!)

    func times(_ s: SeriesShift, _ first: Date, _ allDay: Bool) throws -> (Date, Date) {
        let r = try s.moved(first: first, allDay: allDay, zone: berlin.timeZone, rules: [])
        return (r.start, r.end)
    }

    /// "10-13" to "10-12" for a series that begins on `first` with `rule`: the new rule and first day. `following`: from there on.
    func move(_ rule: String, first: String, _ from: String, _ to: String, allDay: Bool = false, following: Bool = false) -> String {
        func at(_ s: String) -> Date { let p = s.split(separator: "-").map { Int($0)! }; return berlin.date(year: 2026, month: p[0], day: p[1], hour: allDay ? 0 : 10) }
        func ev(_ s: String) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: at(s), end: allDay ? berlin.addDays(at(s), 1) : at(s).addingTimeInterval(3600), isAllDay: allDay) }
        guard let r = try? SeriesShift(old: ev(from), new: ev(to), math: berlin).moved(first: following ? nil : at(first), allDay: allDay, zone: berlin.timeZone, rules: ["RRULE:FREQ=" + rule]) else { return "refused" }
        #expect(allDay || berlin.minutesSinceMidnight(r.start) == 600, "the time of day stays")
        return "\(r.rules[0].dropFirst(11)) \(berlin.month(r.start))-\(berlin.day(r.start))"
    }

    @Test(arguments: [false, true]) func weekly(allDay: Bool) {
        #expect(move("WEEKLY;BYDAY=TU", first: "10-6", "10-13", "10-12", allDay: allDay) == "WEEKLY;BYDAY=MO 10-5")
        #expect(move("WEEKLY", first: "10-6", "10-13", "10-12", allDay: allDay) == "WEEKLY 10-5")
        #expect(move("WEEKLY;BYDAY=TU", first: "10-6", "10-13", "10-12", allDay: allDay, following: true) == "WEEKLY;BYDAY=MO 10-12")
        // the clocks change on 25 October
        #expect(move("WEEKLY;BYDAY=TU", first: "10-6", "10-27", "10-24", allDay: allDay) == "WEEKLY;BYDAY=SA 10-3")
        // the same day again: only the start moves
        #expect(move("WEEKLY;BYDAY=TU;COUNT=5", first: "10-6", "10-13", "10-20", allDay: allDay) == "WEEKLY;BYDAY=TU;COUNT=5 10-13")
    }

    @Test func ofSeveralWeekdaysOnlyTheMovedOneChanges() {
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-14", "10-15") == "WEEKLY;BYDAY=MO,TH 10-5")
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-12", "10-13") == "WEEKLY;BYDAY=TU,WE 10-6")
        // the first event is the other day now, or a day before the old first one
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-12", "10-16") == "WEEKLY;BYDAY=WE,FR 10-7")
        #expect(move("WEEKLY;BYDAY=WE,FR", first: "10-7", "10-16", "10-13") == "WEEKLY;BYDAY=TU,WE 10-6")
        // onto a day the series has already, or by whole weeks: no rule says that
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-14", "10-12") == "refused")
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-14", "10-21") == "refused")
        #expect(move("MONTHLY;BYMONTHDAY=1,15", first: "10-1", "10-15", "11-15") == "refused")
        // this and following: the Wednesday before the new Thursday stays
        #expect(move("WEEKLY;BYDAY=MO,WE", first: "10-5", "10-12", "10-15", following: true) == "WEEKLY;BYDAY=WE,TH 10-14")
    }

    /// Wednesdays and Thursdays, Thursday 8 October goes to Monday 5: the Wednesday between them is not in the new part.
    @Test func anEventTheSeriesNeverHadIsSkipped() throws {
        func ev(_ d: Int) -> CalendarEvent { let s = berlin.date(year: 2026, month: 10, day: d, hour: 10); return CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: s.addingTimeInterval(3600)) }
        let r = try SeriesShift(old: ev(8), new: ev(5), math: berlin).moved(first: nil, allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=WE,TH;COUNT=6"])
        #expect(r.start == ev(5).start && r.rules == ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE;COUNT=7"] && r.skip == [ev(7).start])
    }

    @Test func everyTwoWeeks() {
        #expect(move("WEEKLY;INTERVAL=2;BYDAY=TU", first: "10-6", "10-20", "10-19") == "WEEKLY;INTERVAL=2;BYDAY=MO 10-5")
        #expect(move("WEEKLY;INTERVAL=2;BYDAY=TU,TH", first: "10-6", "10-22", "10-23") == "WEEKLY;INTERVAL=2;BYDAY=TU,FR 10-6")
    }

    @Test func acrossAWeekBorder() {
        #expect(move("WEEKLY;BYDAY=MO", first: "10-5", "10-12", "10-11") == "WEEKLY;BYDAY=SU 10-4")
        #expect(move("WEEKLY;INTERVAL=2;BYDAY=MO", first: "10-5", "10-19", "10-18") == "WEEKLY;INTERVAL=2;BYDAY=SU 10-4")
        #expect(move("WEEKLY;BYDAY=MO,TH", first: "10-5", "10-12", "10-11") == "WEEKLY;BYDAY=TH,SU 10-4")
        // every second week, only one of two days into the week between: no rule says that
        #expect(move("WEEKLY;INTERVAL=2;BYDAY=MO,TH", first: "10-5", "10-19", "10-18") == "refused")
        // with a week from Sunday it is the same week
        #expect(move("WEEKLY;WKST=SU;INTERVAL=2;BYDAY=MO,TH", first: "10-5", "10-19", "10-18") == "WEEKLY;WKST=SU;INTERVAL=2;BYDAY=TH,SU 10-4")
    }

    @Test func monthly() {
        // second Tuesday 13 October to second Monday 12 October; in September that is 8 to 14
        #expect(move("MONTHLY;BYDAY=2TU", first: "9-8", "10-13", "10-12") == "MONTHLY;BYDAY=2MO 9-14")
        #expect(move("MONTHLY;BYDAY=TU;BYSETPOS=2", first: "9-8", "10-13", "10-12") == "MONTHLY;BYDAY=MO;BYSETPOS=2 9-14")
        #expect(move("MONTHLY;BYDAY=-1FR", first: "9-25", "10-30", "10-29") == "MONTHLY;BYDAY=-1TH 9-24")
        #expect(move("MONTHLY;BYDAY=4TU", first: "9-22", "10-27", "10-29") == "MONTHLY;BYDAY=-1TH 9-24", "a fifth Thursday is the last one")
        #expect(move("MONTHLY;BYMONTHDAY=13", first: "9-13", "10-13", "10-15") == "MONTHLY;BYMONTHDAY=15 9-15")
        #expect(move("MONTHLY", first: "8-1", "10-1", "9-30") == "MONTHLY 7-30")
        #expect(move("MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=1", first: "9-1", "10-1", "10-2") == "refused")
        #expect(move("YEARLY;BYMONTH=10;BYDAY=2TU", first: "10-13", "10-13", "11-2") == "YEARLY;BYMONTH=11;BYDAY=1MO 11-2")
    }

    @Test func theEndGoesAlongWhenTheLastEventWould() {
        #expect(move("WEEKLY;BYDAY=TU;UNTIL=20261020T080000Z", first: "10-6", "10-13", "10-14") == "WEEKLY;BYDAY=WE;UNTIL=20261021T080000Z 10-7")
        #expect(move("WEEKLY;BYDAY=TU;UNTIL=20261020", first: "10-6", "10-13", "10-14", allDay: true) == "WEEKLY;BYDAY=WE;UNTIL=20261021 10-7")
        #expect(move("WEEKLY;BYDAY=TU;UNTIL=20261020T080000Z", first: "10-6", "10-13", "10-12") == "WEEKLY;BYDAY=MO;UNTIL=20261019T080000Z 10-5")
        #expect(move("WEEKLY;BYDAY=MO,WE;UNTIL=20261021T080000Z", first: "10-5", "10-14", "10-15") == "WEEKLY;BYDAY=MO,TH;UNTIL=20261022T080000Z 10-5")
    }

    /// Every weekly rule of one or two days, every move of up to six days: the events are the old ones, with the moved day's elsewhere.
    @Test func everyWeeklyMoveGivesTheSameEventsMoved() throws {
        let base = berlin.date(year: 2026, month: 10, day: 5, hour: 10), far = berlin.addDays(base, 60)      // a Monday
        for interval in [1, 2] { for a in 0..<7 { for b in a..<7 { for by in -6...6 where by != 0 { for pick in Set([a, b]) {
            let wd = { (i: Int) in (i + 1) % 7 + 1 }
            let rule = Recurrence(frequency: .weekly, interval: interval, weekdays: Array(Set([wd(a), wd(b)])).sorted())
            let was = RepeatRules.starts(rule, first: berlin.addDays(base, a), through: far, math: berlin)
            let from = berlin.addDays(base, pick + 7 * interval), to = berlin.addDays(from, by)
            func ev(_ d: Date) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: d, end: d.addingTimeInterval(3600)) }
            guard let r = try? SeriesShift(old: ev(from), new: ev(to), math: berlin).moved(first: was[0], allDay: false, zone: berlin.timeZone, rules: RRule.lines(rule, zone: berlin.timeZone)) else {
                #expect(a != b && (interval == 2 || [wd(a), wd(b)].contains(berlin.calendar.component(.weekday, from: to)))); continue
            }
            let day = berlin.calendar.component(.weekday, from: from)
            let want = Set(was.map { berlin.calendar.component(.weekday, from: $0) == day ? berlin.addDays($0, by) : $0 }).filter { $0 < berlin.addDays(base, 40) }
            let got = RepeatRules.starts(try #require(RRule.recurrence(r.rules)), first: r.start, through: far, math: berlin).filter { $0 < berlin.addDays(base, 40) && !r.skip.contains($0) }
            #expect(Set(got) == want && r.skip.count < 2, "\(interval) \(a) \(b) \(pick) \(by)")
        } } } } }
    }

    /// Two weekdays and an end, cut a second before an event or with it: the moved series has no event more and none less.
    @Test func everyWeeklyMoveKeepsTheLastEvent() throws {
        let base = berlin.date(year: 2026, month: 10, day: 5, hour: 10)      // a Monday
        func ev(_ d: Date) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: d, end: d.addingTimeInterval(3600)) }
        for a in 0..<6 { for b in (a + 1)..<7 { for by in -6...6 where by != 0 { for pick in [a, b] { for end in 15...21 { for cut in [0.0, 1] {
            let until = berlin.addDays(base, end).addingTimeInterval(-cut), wd = { (i: Int) in (i + 1) % 7 + 1 }
            let rule = Recurrence(frequency: .weekly, weekdays: [wd(a), wd(b)].sorted()), first = berlin.addDays(base, a), from = berlin.addDays(base, pick + 7), to = berlin.addDays(from, by)
            let line = RRule.lines(rule, zone: berlin.timeZone)[0] + ";UNTIL=" + RRule.stamp(until)
            guard let r = try? SeriesShift(old: ev(from), new: ev(to), math: berlin).moved(first: first, allDay: false, zone: berlin.timeZone, rules: [line]) else { continue }
            let was = RepeatRules.starts(rule, first: first, through: berlin.addDays(base, 60), math: berlin).filter { $0 <= until }
            let day = berlin.calendar.component(.weekday, from: from)
            let want = Set(was.map { berlin.calendar.component(.weekday, from: $0) == day ? berlin.addDays($0, by) : $0 })
            var new = try #require(RRule.recurrence(r.rules)); new.until = nil
            let stop = try #require(RRule.parts(r.rules[0]).first { $0.key == "UNTIL" }.flatMap { RRule.until($0.value) })
            let got = RepeatRules.starts(new, first: r.start, through: berlin.addDays(base, 60), math: berlin).filter { $0 <= stop && !r.skip.contains($0) }
            #expect(Set(got) == want, "\(a) \(b) \(pick) \(by) \(end) \(cut)")
        } } } } } }
    }

    @Test func theEndOfACutSeries() throws {
        // without the event on the day of the end, also by months
        #expect(move("WEEKLY;BYDAY=MO,WE;UNTIL=20261019T075959Z", first: "10-5", "10-14", "10-15") == "WEEKLY;BYDAY=MO,TH;UNTIL=20261019T075959Z 10-5")
        #expect(move("MONTHLY;BYMONTHDAY=20;UNTIL=20261020T075959Z", first: "8-20", "9-20", "9-19") == "MONTHLY;BYMONTHDAY=19;UNTIL=20260920T075959Z 8-19")
        #expect(move("MONTHLY;BYMONTHDAY=20;UNTIL=20261020T080000Z", first: "8-20", "9-20", "9-22") == "MONTHLY;BYMONTHDAY=22;UNTIL=20261022T080000Z 8-22")
        // an all-day series gets a time: its last day stays
        let day = berlin.date(year: 2026, month: 10, day: 13), old = CalendarEvent(id: "a", calendarID: "c", title: "", start: day, end: berlin.addDays(day, 1), isAllDay: true)
        let new = CalendarEvent(id: "a", calendarID: "c", title: "", start: day.addingTimeInterval(36000), end: day.addingTimeInterval(39600))
        for first in [berlin.addDays(day, -7), nil] {
            #expect(try SeriesShift(old: old, new: new, math: berlin).moved(first: first, allDay: true, zone: berlin.timeZone, rules: ["RRULE:FREQ=DAILY;UNTIL=20261020"]).rules == ["RRULE:FREQ=DAILY;UNTIL=20261020T080000Z"])
        }
    }

    /// A Friday night of 8 hours goes to the night when the clocks change: by the clock it is as long as before, the others stay 8 hours.
    @Test func theNightWhenTheClocksChangeIsNoNewLength() throws {
        func at(_ d: Int, _ h: Int) -> Date { berlin.date(year: 2026, month: 10, day: d, hour: h) }
        func ev(_ a: Date, _ b: Date) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: a, end: b) }
        for end in [at(25, 6), at(24, 22).addingTimeInterval(8 * 3600)] {
            let r = try SeriesShift(old: ev(at(23, 22), at(24, 6)), new: ev(at(24, 22), end), math: berlin).moved(first: at(2, 22), last: at(3, 6), allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=FR"])
            #expect(r.start == at(3, 22) && r.end == at(4, 6))
        }
        // the first event of the series is in that night
        let r = try SeriesShift(old: ev(at(31, 22), at(32, 6)), new: ev(at(30, 22), at(31, 6)), math: berlin).moved(first: at(24, 22), last: at(25, 6), allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=SA"])
        #expect(r.start == at(23, 22) && r.end == at(24, 6))
    }

    /// The rule goes by the series' time zone: Tuesday 23:00 in New York is Wednesday in Berlin.
    @Test func theWeekdayIsTheOneOfTheSeriesTimeZone() throws {
        let ny = TimeZone(identifier: "America/New_York")!, m = CalendarMath(timeZone: ny)
        func ev(_ d: Int) -> CalendarEvent { let s = m.date(year: 2026, month: 10, day: d, hour: 23); return CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: s.addingTimeInterval(3600), timeZoneID: ny.identifier) }
        let r = try SeriesShift(old: ev(13), new: ev(14), math: berlin).moved(first: ev(6).start, allDay: false, zone: ny, rules: ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE:20261021T030000Z"])
        #expect(r.rules == ["RRULE:FREQ=WEEKLY;BYDAY=WE", "EXDATE:20261022T030000Z"] && r.start == ev(7).start, "a skipped week stays skipped")
    }

    @Test func skippedDaysFollowTheTimeToo() throws {
        func ev(_ d: Int, _ h: Int, allDay: Bool = false) -> CalendarEvent { let s = berlin.date(year: 2026, month: 10, day: d, hour: h); return CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: s.addingTimeInterval(allDay ? 86400 : 3600), isAllDay: allDay) }
        func rules(_ old: CalendarEvent, _ new: CalendarEvent) throws -> [String] {
            try SeriesShift(old: old, new: new, math: berlin).moved(first: ev(6, 10).start, allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE;TZID=Europe/Berlin:20261020T100000"]).rules
        }
        #expect(try rules(ev(13, 10), ev(13, 12)) == ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE:20261020T100000Z"])
        #expect(try rules(ev(13, 10), ev(12, 0, allDay: true)) == ["RRULE:FREQ=WEEKLY;BYDAY=MO", "EXDATE;VALUE=DATE:20261019"])
        #expect(try rules(ev(13, 10), ev(13, 10)) == ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE;TZID=Europe/Berlin:20261020T100000"])
    }

    /// Also for "This and following" on the same day, and when the opened day had been moved alone before.
    @Test func skippedDaysFollowTheTimeOfThisAndFollowing() throws {
        func ev(_ d: Int, _ h: Int) -> CalendarEvent { let s = berlin.date(year: 2026, month: 10, day: d, hour: h); return CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: s.addingTimeInterval(3600)) }
        let lines = ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE;TZID=Europe/Berlin:20261020T100000"]
        for from in [ev(13, 10), ev(13, 15)] {
            let r = try SeriesShift(old: from, new: ev(13, 12), place: ev(13, 10).start, math: berlin).moved(first: nil, allDay: false, zone: berlin.timeZone, rules: lines)
            #expect(r.rules == ["RRULE:FREQ=WEEKLY;BYDAY=TU", "EXDATE:20261020T100000Z"] && r.start == ev(13, 12).start && r.end == ev(13, 13).start)
        }
    }

    /// The opened event is two hours long alone: a new name, day or time for all does not make the others that long. A new length does.
    @Test func aLengthOfItsOwnStaysItsOwn() throws {
        func ev(_ d: Int, _ h: Int, _ hours: Int, _ title: String = "") -> CalendarEvent { let s = berlin.date(year: 2026, month: 10, day: d, hour: h); return CalendarEvent(id: "a", calendarID: "c", title: title, start: s, end: s.addingTimeInterval(Double(hours) * 3600)) }
        func hours(_ old: CalendarEvent, _ new: CalendarEvent) throws -> Double {
            let r = try SeriesShift(old: old, new: new, math: berlin).moved(first: ev(6, 10, 1).start, last: ev(6, 10, 1).end, allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=TU"])
            return r.end.timeIntervalSince(r.start) / 3600
        }
        #expect(try hours(ev(13, 10, 2), ev(13, 10, 2, "Yoga")) == 1 && hours(ev(13, 10, 2), ev(13, 12, 2)) == 1 && hours(ev(13, 10, 2), ev(12, 10, 2)) == 1)
        #expect(try hours(ev(13, 10, 2), ev(13, 10, 3)) == 3)
        // made all day alone
        var day = ev(13, 0, 24); day.isAllDay = true
        let r = try SeriesShift(old: day, new: day, math: berlin).moved(first: ev(6, 10, 1).start, last: ev(6, 10, 1).end, allDay: false, zone: berlin.timeZone, rules: [])
        #expect(r.start == ev(6, 10, 1).start && r.end == ev(6, 10, 1).end)
    }

    /// A series that was cut on Tuesday 20 October ends the second before that event. An hour earlier it would get that event back.
    @Test func theEndGoesAlongWithTheTimeOfDay() throws {
        func ev(_ d: Int, _ h: Int) -> CalendarEvent { let s = berlin.date(year: 2026, month: 10, day: d, hour: h); return CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: s.addingTimeInterval(3600)) }
        func end(_ until: String, _ h: Int) throws -> String {
            let r = try SeriesShift(old: ev(13, 10), new: ev(13, h), math: berlin).moved(first: ev(6, 10).start, allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;BYDAY=TU;UNTIL=" + until])
            return String(r.rules[0].split(separator: "=").last!)
        }
        #expect(try end("20261020T075959Z", 9) == "20261020T065959Z" && end("20261020T075959Z", 12) == "20261020T075959Z", "not one more")
        #expect(try end("20261020T080000Z", 12) == "20261020T100000Z" && end("20261020T080000Z", 9) == "20261020T080000Z", "not one less")
        #expect(try end("20261020T215959Z", 12) == "20261020T215959Z", "the end of a day stays that day")
        var day = ev(13, 0); day.isAllDay = true; day.end = berlin.addDays(day.start, 1)
        let r = try SeriesShift(old: ev(13, 10), new: day, math: berlin).moved(first: ev(6, 10).start, allDay: false, zone: berlin.timeZone, rules: ["RRULE:FREQ=WEEKLY;UNTIL=20261020T075959Z"])
        #expect(r.rules == ["RRULE:FREQ=WEEKLY;UNTIL=20261019T215959Z"], "all day begins at midnight, also on the day after the end")
    }

    @Test func placesBeforeTheMovedOne() {
        let first = berlin.date(year: 2026, month: 10, day: 5, hour: 10), e = CalendarEvent(id: "a", calendarID: "c", title: "", start: berlin.addDays(first, 9), end: berlin.addDays(first, 9))
        #expect(SeriesShift(old: e, new: e, math: berlin).count(first: first, allDay: false, zone: berlin.timeZone, rule: "RRULE:FREQ=WEEKLY;COUNT=9;BYDAY=MO,WE") == 3)
    }

    @Test func aSeriesThatBecomesAllDayStartsAtMidnightAlsoAfterTheClocksChanged() throws {
        let berlin = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!)
        func at(_ m: Int, _ d: Int, _ h: Int = 0) -> Date { berlin.date(year: 2026, month: m, day: d, hour: h) }
        func ev(_ s: Date, _ e: Date, _ allDay: Bool) -> CalendarEvent { CalendarEvent(id: "a", calendarID: "c", title: "", start: s, end: e, isAllDay: allDay) }
        let timed = ev(at(11, 3, 10), at(11, 3, 11), false), day = ev(at(11, 4), at(11, 5), true)
        #expect(try times(SeriesShift(old: timed, new: day, math: berlin), at(10, 6, 10), false) == (at(10, 7), at(10, 8)))
        #expect(try times(SeriesShift(old: day, new: timed, math: berlin), at(10, 7), true) == (at(10, 6, 10), at(10, 6, 11)))
        #expect(try times(SeriesShift(old: timed, new: ev(at(11, 3, 12), at(11, 3, 14), false), math: berlin), at(10, 6, 10), false) == (at(10, 6, 12), at(10, 6, 14)))
        // the clocks go back on 25 October; the series began before
        let sat = ev(at(10, 24, 10), at(10, 24, 11), false), sun = ev(at(10, 25, 10), at(10, 25, 11), false)
        #expect(try times(SeriesShift(old: sat, new: sun, math: berlin), at(10, 3, 10), false) == (at(10, 4, 10), at(10, 4, 11)))
        #expect(try times(SeriesShift(old: timed, new: ev(at(11, 3, 11), at(11, 3, 12), false), math: berlin), at(10, 7), true) == (at(10, 7, 11), at(10, 7, 12)))
    }
}
