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

    @Test func onlyCallsNotify() {
        #expect(active([call(conferencing: "")], -5).isEmpty)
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
        #expect(!MeetingAlerts.isOver(key: k, now: at(9)))
        #expect(MeetingAlerts.isOver(key: k, now: at(10)))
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
}
