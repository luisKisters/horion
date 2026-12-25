import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("The agenda on a busy day")
struct AgendaTests {
    let math = DemoDataV4.math, now = DemoDataV4.now
    func event(_ title: String, _ from: Int, _ minutes: Int, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        let s = now.addingTimeInterval(Double(from) * 60)
        var e = CalendarEvent(id: title, calendarID: "c", title: title, start: s, end: s.addingTimeInterval(Double(minutes) * 60))
        change(&e)
        return e
    }

    @Test func everythingThatRunsShows() {
        let t = PanelToday.build([event("Fair", -2000, 4000), event("Workshop", -60, 120), event("Call", -5, 30), event("Pill", -5, 10)], now: now, math: math)
        #expect(t.live?.title == "Call" && Set(t.alsoLive.map(\.title)) == ["Fair", "Workshop", "Pill"])
    }

    @Test func allDayEventsOfTodayMostRelevantFirst() {
        let day = math.startOfDay(now)
        func allDay(_ title: String, _ from: Int, _ to: Int, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
            var e = CalendarEvent(id: title, calendarID: "c", title: title, start: math.addDays(day, from), end: math.addDays(day, to), isAllDay: true, availability: .free)
            change(&e)
            return e
        }
        let list = [allDay("Yesterday", -1, 0), allDay("Tomorrow", 1, 2), allDay("Trip", -3, 2), allDay("Birthday", 0, 1), allDay("Asked", 0, 1) { $0.status = .needsAction },
                    allDay("Day off", 0, 1) { $0.availability = .busy }, allDay("Not me", 0, 1) { $0.status = .declined }]
        let t = PanelToday.build(list, now: now, math: math)
        #expect(t.allDay.map(\.title) == ["Day off", "Birthday", "Trip", "Asked"] && t.live == nil && t.alsoLive.isEmpty && t.next == nil)
    }

    @Test func theCallOfAFairWaitsBehindTheNextMeeting() {
        let m = makeModelV4(), call = { (e: inout CalendarEvent) in e.conferencing = "https://meet.google.com/abc-defg-hij" }
        m.refreshPanelToday([event("Fair", -2000, 4000, call), event("Review", 5, 30, call)])
        #expect(m.leadCallEvent?.title == "Review")
    }

    @Test func onlyTheCallThatTheKeyJoinsShowsTheKey() {
        let m = makeModelV4(), call = { (e: inout CalendarEvent) in e.conferencing = "https://meet.google.com/abc-defg-hij" }
        m.refreshPanelToday([event("Meeting", -50, 60, call), event("Focus", -20, 60), event("Review", 10, 30, call)])
        let t = m.panelState.today
        #expect(t.live?.title == "Focus" && t.next.map(m.hasJoinKey) == false && t.alsoLive.map(m.hasJoinKey) == [true])
    }

    @Test func aShortMeetingIsNextAShortTaskIsNot() {
        let list = [event("Pill", 10, 5), event("Standup", 20, 15) { $0.conferencing = "https://meet.google.com/abc-defg-hij" }, event("Lunch", 60, 60)]
        let t = PanelToday.build(list, now: now, math: math)
        #expect(t.next?.title == "Standup" && t.later.map(\.title) == ["Pill", "Lunch"])
    }

    @Test func aTypoShowsWhatComesClose() {
        let m = makeModelV4()
        m.setColumnQuery("stadnup")
        #expect(m.searchIsLoose && m.columnResults.flatMap(\.events).contains { $0.title == "Standup" })
        m.setColumnQuery("standup")
        #expect(!m.searchIsLoose && m.highlightedResult?.title == "Standup")
    }
}
