import Foundation
import Testing
@testable import HorionKit

@Suite struct MeetingAlertsTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    func call(_ id: String = "a", reminders: [Int] = [10], status: ResponseStatus = .confirmed, conferencing: String = "https://meet.google.com/abc-defg-hij") -> CalendarEvent {
        CalendarEvent(id: id, calendarID: "c", title: id, start: start, end: start.addingTimeInterval(1800), status: status,
                      conferencing: conferencing, reminders: reminders)
    }
    func at(_ minutes: Double) -> Date { start.addingTimeInterval(minutes * 60) }
    func active(_ e: [CalendarEvent], _ m: Double, closed: [String: Date] = [:], lead: Bool = true) -> [MeetingAlert] {
        MeetingAlerts.active(events: e, now: at(m), closed: closed, leadMinute: lead)
    }

    @Test func whoNeverNotifies() {
        #expect(active([call(status: .declined, conferencing: "")], -5).isEmpty)
        #expect(active([call(status: .declined)], -5).isEmpty)
        var teammate = call(); teammate.ownerEmail = "x@y.z"
        #expect(active([teammate], -5).isEmpty)
        #expect(active([call()], -5).count == 1)
    }

    @Test func earlyReminderHasNoJoin() {
        #expect(active([call()], -11).isEmpty)
        let a = active([call()], -10)
        #expect(a.count == 1 && a[0].canJoin == false)
        #expect(active([call()], -5)[0].canJoin)
        #expect(active([call()], 9.9)[0].canJoin)
        #expect(active([call()], 10).isEmpty)
    }

    @Test func closedComesBackAtTheNextFire() {
        let e = call(reminders: [30, 10])
        let k = MeetingAlerts.key(of: e)
        let closed = [k: at(-20)]
        #expect(active([e], -15, closed: closed).isEmpty)
        #expect(active([e], -10, closed: closed).count == 1)
        // The 1 min Join notification comes back too, as no reminder is at 5 min or closer.
        #expect(active([e], -1, closed: [k: at(-5)]).count == 1)
        #expect(active([e], -1, closed: [k: at(-5)], lead: false).isEmpty)
        #expect(active([e], -1, closed: [k: .distantFuture]).isEmpty)
    }

    @Test func leadMinuteOnlyWhenNoCloseReminder() {
        #expect(MeetingAlerts.fireTimes(call(reminders: [10]), leadMinute: true) == [at(-10), at(-1)])
        #expect(MeetingAlerts.fireTimes(call(reminders: [5]), leadMinute: true) == [at(-5)])
        #expect(MeetingAlerts.fireTimes(call(reminders: []), leadMinute: true) == [at(-1)])
        #expect(MeetingAlerts.fireTimes(call(reminders: []), leadMinute: false).isEmpty)
    }

    @Test func soonestFirstAndOncePerMeeting() {
        var b = call("b"); b.start = at(5); b.end = at(30)
        var dup = call("a2"); dup.externalID = "x"
        var a = call("a"); a.externalID = "x"
        let list = active([b, dup, a], 0)
        #expect(list.map(\.event.id) == ["a", "b"])
        #expect(active([b, dup, a], 0, closed: [MeetingAlerts.key(of: a): at(0)]).map(\.event.id) == ["b"])
    }

    @Test func copiesWithDifferentReminders() {
        var a = call("a", reminders: [5]); a.externalID = "x"
        var b = call("b", reminders: [10]); b.externalID = "x"
        // One notification for the meeting, from whichever copy's reminder is due.
        #expect(active([a, b], -10).map(\.firedAt) == [at(-10)])
        #expect(active([a, b], -5).map(\.firedAt) == [at(-5)])
        // The notification's event is a copy as it is, without the other copy's reminders (opening and editing it saves it).
        #expect(active([a, b], -10).map(\.event) == [a])
        // The 10 min reminder was closed; the other copy's 5 min reminder still shows.
        #expect(active([a, b], -5, closed: [MeetingAlerts.key(of: a): at(-8)]).count == 1)
        // One copy has a 5 min reminder, so the meeting gets no extra 1 min notification after a close.
        #expect(active([a, b], -1, closed: [MeetingAlerts.key(of: a): at(-2)]).isEmpty)
        #expect(MeetingAlerts.nextChange(events: [a, b], now: at(-2), leadMinute: true) == at(10))
    }

    @Test func recordsGoAfterTheMeeting() {
        let k = MeetingAlerts.key(of: call())
        #expect(!MeetingAlerts.isOver(key: k, now: at(60 * 23)))
        #expect(MeetingAlerts.isOver(key: k, now: at(60 * 24)))
    }

    @Test func nextChange() {
        let e = call(reminders: [10])
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-20), leadMinute: true) == at(-10))
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-10), leadMinute: true) == at(-5))
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-5), leadMinute: true) == at(-1))
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-1), leadMinute: true) == at(10))
        #expect(MeetingAlerts.nextChange(events: [e], now: at(10), leadMinute: true) == nil)
    }

    @Test func countdown() {
        #expect(MeetingAlerts.countdown(call(), now: at(-4.5)) == "in 5 min")
        #expect(MeetingAlerts.countdown(call(), now: at(-0.2)) == "in 1 min")
        #expect(MeetingAlerts.countdown(call(), now: at(0.5)) == "now")
        #expect(MeetingAlerts.countdown(call(), now: at(4.2)) == "started 4 min ago")
        #expect(MeetingAlerts.countdown(call(), now: at(-90)) == "in 1 h 30 min")
        #expect(MeetingAlerts.countdown(call(), now: at(-60 * 24)) == "in 1 day")
    }

    // MARK: Events without a call

    let berlin: Calendar = { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "Europe/Berlin")!; return c }()
    func day(_ d: Int, _ h: Int, _ m: Int = 0) -> Date { berlin.date(from: DateComponents(year: 2026, month: 10, day: d, hour: h, minute: m))! }
    func allDay(_ reminders: [Int]) -> CalendarEvent {
        CalendarEvent(id: "day", calendarID: "c", title: "Rent", start: day(10, 0), end: day(12, 0), isAllDay: true, reminders: reminders)
    }

    @Test func plainReminderGoesAwayByItself() {
        let e = call(reminders: [30, 0], conferencing: "")
        #expect(active([e], -31).isEmpty)
        #expect(active([e], -30).map(\.canJoin) == [false])
        #expect(active([e], -20).isEmpty, "10 min later it is gone")
        #expect(active([e], 0).map(\.canJoin) == [false], "no Join without a call")
        #expect(active([e], 9).count == 1 && active([e], 10).isEmpty)
        #expect(active([call(reminders: [], conferencing: "")], -1).isEmpty, "no reminder, no notification; the 1 min one is for calls")
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-30), leadMinute: true) == at(-20))
        #expect(MeetingAlerts.nextChange(events: [e], now: at(-20), leadMinute: true) == at(0))
    }

    @Test func callRemindedADayAheadGoesAwayToo() {
        let e = call(reminders: [24 * 60, 60])
        #expect(active([e], -24 * 60).count == 1 && active([e], -24 * 60 + 10).isEmpty)
        #expect(active([e], -60).count == 1 && active([e], -30).count == 1, "in the last hour it stays")
    }

    @Test func reminderWhileAwayWaitsForTheReturn() {
        let e = call(reminders: [120], conferencing: "")
        func seen(_ m: Double, back: Date) -> Int {
            MeetingAlerts.active(events: [e], now: at(m), closed: [:], leadMinute: true, away: DateInterval(start: at(-180), end: back)).count
        }
        #expect(seen(-60, back: .distantFuture) == 0, "the screen is off")
        #expect(seen(-60, back: at(-60)) == 1 && seen(-51, back: at(-60)) == 1 && seen(-50, back: at(-60)) == 0)
        #expect(seen(30, back: at(30)) == 0, "back after the start: too late")
        #expect(MeetingAlerts.active(events: [e], now: at(-60), closed: [:], leadMinute: true).isEmpty, "was here: seen or not, it is over")
    }

    @Test func aCloseHoldsAfterTheNextAbsence() {
        // due while away, closed on the return, then away again for a moment: both are one absence
        let e = call(reminders: [120], conferencing: "")
        let away = DateInterval(start: at(-180), end: at(-50))
        #expect(MeetingAlerts.active(events: [e], now: at(-49), closed: [MeetingAlerts.key(of: e): at(-60)], leadMinute: true, away: away).isEmpty)
    }

    @Test func theCopyWithTheLinkWins() {
        var a = call("a", conferencing: ""); a.externalID = "x"
        var b = call("b"); b.externalID = "x"
        #expect(active([a, b], -1).map(\.canJoin) == [true])
    }

    @Test func allDayNeverInTheNight() {
        func fires(_ r: [Int]) -> [Date] { MeetingAlerts.fireTimes(allDay(r), leadMinute: true, calendar: berlin) }
        #expect(fires([0]) == [day(10, 8)], "midnight waits for the morning")
        #expect(fires([15 * 60]) == [day(9, 9)], "9:00 the day before stays")
        #expect(fires([24 * 60]) == [day(9, 8)])
        #expect(fires([17 * 60]) == [day(9, 7)] && fires([2 * 60]) == [day(9, 22)])
        #expect(fires([10]).isEmpty, "the calendar's default for timed events is not for whole days")
        // back at 2:00: still not in the night
        let away = DateInterval(start: day(9, 6), end: day(10, 2))
        func after(_ d: Date) -> Int { MeetingAlerts.active(events: [allDay([15 * 60])], now: d, closed: [:], leadMinute: true, away: away, calendar: berlin).count }
        #expect(after(day(10, 2)) == 0 && after(day(10, 8)) == 1)
        // also in the night when the clocks go back (25 October)
        var e = allDay([0]); e.start = day(25, 0); e.end = day(26, 0)
        #expect(MeetingAlerts.fireTimes(e, leadMinute: true, calendar: berlin) == [day(25, 8)])
        // a close at 8:05 holds, though the event began at midnight
        let k = MeetingAlerts.key(of: allDay([0]))
        #expect(!MeetingAlerts.isOver(key: k, now: day(10, 9)))
        #expect(MeetingAlerts.active(events: [allDay([0])], now: day(10, 8, 6), closed: [k: day(10, 8, 5)], leadMinute: true, calendar: berlin).isEmpty)
        #expect(MeetingAlerts.countdown(allDay([0]), now: day(10, 8), calendar: berlin) == "today")
        #expect(MeetingAlerts.countdown(allDay([0]), now: day(9, 23), calendar: berlin) == "tomorrow")
        #expect(MeetingAlerts.countdown(allDay([0]), now: day(7, 9), calendar: berlin) == "in 3 days")
    }

    @Test func callsToJoinComeFirst() {
        var early = call("early", reminders: [0], conferencing: ""); early.start = at(-4)
        #expect(active([early, call("join")], -4).map(\.event.id) == ["join", "early"])
    }
}
