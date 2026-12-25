import Testing
import Foundation
@testable import HorionKit

@Suite("Search and the menu bar as a new person uses them")
struct SearchTests {
    let math = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!, firstWeekday: 2)
    var now: Date { math.date(year: 2026, month: 10, day: 4, hour: 15, minute: 10) }
    func event(_ title: String, _ minutes: Int = 0, length: Int = 60, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        let s = now.addingTimeInterval(Double(minutes) * 60)
        var e = CalendarEvent(id: title, calendarID: "c", title: title, start: s, end: s.addingTimeInterval(Double(length) * 60))
        change(&e)
        return e
    }
    func titles(_ g: [SearchGroup]) -> [String] { g.flatMap(\.events).map(\.title) }

    @Test func hiddenTextIsNotFound() {
        let list = [event("Dinner") { $0.notes = "Bring <b>plates</b><br>please\n\n" + MeetNotes.boilerplate("abc-defg-hij") }, event("Meet Sam")]
        #expect(titles(EventSearch.search(list, query: "meet", math: math)) == ["Meet Sam"])
        #expect(EventSearch.search(list, query: "br", math: math).flatMap(\.events).count == 1)      // "Bring", not the tag
        #expect(titles(EventSearch.search(list, query: "plates", math: math)) == ["Dinner"])
    }

    @Test func oneSlipIsForgiven() {
        let list = [event("Standup"), event("Zahnarzt Dr. Weber"), event("Lunch with Theo"), event("Concert")]
        for (typed, want) in [("stadnup", "Standup"), ("standp", "Standup"), ("stanndup", "Standup"), ("stamdup", "Standup"), ("zahnartz", "Zahnarzt Dr. Weber"), ("lunhc theo", "Lunch with Theo"), ("standpu", "Standup")] {
            #expect(EventSearch.search(list, query: typed, math: math).isEmpty && titles(EventSearch.similar(list, query: typed, math: math)) == [want], "\(typed)")
        }
        #expect(titles(EventSearch.similar([event("Stand-up Sam")], query: "stnad-up", math: math)) == ["Stand-up Sam"])
        for typed in ["xyz", "teh", "stnadpu", "holiday", ""] { #expect(EventSearch.similar(list, query: typed, math: math).isEmpty, "\(typed)") }
    }

    /// The next letter of a search that finds thousands of events, all with notes that must be cleaned first. Read again for each letter it took seconds here.
    @Test func theNextLetterIsFastWithTenThousandEvents() {
        let list = (0..<10_000).map { i in event("Sync \(i)", i) { $0.notes = "<p>Agenda <b>\(i)</b></p><br>more\n\n" + MeetNotes.boilerplate("abc-defg-hij") } }
        let texts = SearchTexts(), clock = ContinuousClock()
        var found = 0
        let first = clock.measure { found = EventSearch.search(list, query: "m", math: math, near: now, texts: texts).flatMap(\.events).count }
        let next = clock.measure { _ = EventSearch.search(list, query: "mo", math: math, near: now, texts: texts); _ = EventSearch.search(list, query: "zebra", math: math, near: now, texts: texts); _ = EventSearch.similar(list, query: "zebra", math: math) }
        #expect(found == 200 && first < .seconds(2) && next < .milliseconds(500), "\(first), then \(next)")
    }

    /// What is kept from the letter before follows the event.
    @Test func aChangedEventIsReadAgain() {
        let texts = SearchTexts()
        func finds(_ q: String, _ e: CalendarEvent) -> Bool { !EventSearch.search([e], query: q, math: math, texts: texts).isEmpty }
        var e = event("Caf\u{E9} Z\u{FC}rich") { $0.notes = "Bring <b>plates</b>" }
        #expect(finds("cafe zurich", e) && finds("CAFE\u{301}", e) && finds("plates", e) && !finds("cups", e) && !finds("<b>", e))
        e.notes = "Bring <b>cups</b>"
        #expect(finds("cups", e) && !finds("plates", e))
        e.attendees = [Attendee(email: "lea@example.com", name: "L\u{E9}a")]
        #expect(finds("lea cups", e))
        // an event that moved can be in the list twice for a moment, with one id
        let old = event("Dinner") { $0.id = "x"; $0.notes = "<b>red</b><br>" }, new = event("Lunch", 60) { $0.id = "x"; $0.notes = "<b>blue</b><br>" }
        #expect(titles(EventSearch.search([old, new], query: "red", math: math)) == ["Dinner"] && titles(EventSearch.search([old, new], query: "blue", math: math)) == ["Lunch"])
    }

    @Test func theCommandMenuTakesWordsInAnyOrder() {
        let list = [event("Lunch with Theo") { $0.location = "Market Hall" }]
        #expect(EventSearch.nearest(list, query: "theo lunch market", today: now, math: math, limit: 5).count == 1)
    }

    @Test func theMenuBarNamesAndPicksWhatRuns() {
        let fmt = Fmt(math: math, use24h: true)
        let trip = event("Conference", -600, length: 3000), talk = event("", -10)
        let m = MenuBarMenu.build(events: [trip, talk], now: now, fmt: fmt) { _ in "#000000" }
        #expect(m.itemTitle == "(No title)" && m.head?.title == "(No title)" && m.sections.first?.rows.map(\.title) == ["Conference"])
        #expect(MenuBarMenu.build(events: [trip], now: now, fmt: fmt) { _ in "#000000" }.focus == nil)
    }
}
