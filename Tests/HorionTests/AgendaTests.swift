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

    @Test func theCallOfAFairWaitsBehindTheNextMeeting() {
        let m = makeModelV4(), call = { (e: inout CalendarEvent) in e.conferencing = "https://meet.google.com/abc-defg-hij" }
        m.refreshPanelToday([event("Fair", -2000, 4000, call), event("Review", 5, 30, call)])
        #expect(m.leadCallEvent?.title == "Review")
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
