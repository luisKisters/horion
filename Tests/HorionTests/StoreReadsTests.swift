import Testing
import Foundation
@testable import Horion
@testable import HorionKit

@MainActor
@Suite("Store reads")
struct StoreReadsTests {
    /// A weekly series of a year, its fourth occurrence selected, the store's counters at zero.
    func series() throws -> (AppModel, CountingStore, CalendarEvent) {
        let s = CountingStore()
        let m = AppModel(store: s, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        let start = m.math.date(on: m.math.startOfDay(m.now), minutes: 6 * 60)
        let made = try s.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Stretch", start: start, end: start.addingTimeInterval(1800),
                                              recurrence: Recurrence(frequency: .weekly)), notify: false)
        let e = try #require(s.series(of: made).sorted { $0.start < $1.start }.dropFirst(3).first)
        m.go(to: e.start); m.select(eventID: e.id)
        s.reset()
        return (m, s, e)
    }

    /// HORION-67: no delete, undo, dialog, step or navigation reads more than the weeks around the view.
    @Test(arguments: [EditSpan.this, .future, .all]) func deleteAndUndoReadOnlyTheView(span: EditSpan) throws {
        let (m, s, e) = try series()
        let before = s.base.events(in: DateInterval(start: .distantPast, end: .distantFuture))
        m.requestDeleteSelected()
        #expect(m.overlay == .deleteRecurring(e.id) && m.spanChoices(e.id).contains(.future))
        #expect(s.reads.isEmpty, "opening the dialog reads nothing")
        #expect(m.delete(e, span: span) && m.toast?.undo == true)
        #expect(m.event(id: e.id) == nil)
        m.undo()
        #expect(s.reads.allSatisfy { $0 <= 22 }, "\(s.reads)")
        let after = s.base.events(in: DateInterval(start: .distantPast, end: .distantFuture))
        #expect(after.map(\.id).sorted() == before.map(\.id).sorted())
    }

    @Test func stepsReadOnlyTheView() throws {
        let (m, s, e) = try series()
        m.openSearchResult(try #require(m.store.occurrence(of: e, after: true)))
        #expect(m.selectedEvent.map { m.math.daysBetween(e.start, $0.start) } == 7)
        let later = try #require(m.selectedEvent)
        m.openSearchResult(try #require(m.store.occurrence(of: later, after: false)))
        #expect(m.selectedEventID == e.id)
        m.next(); m.previous(); m.goToToday()
        #expect(s.reads.allSatisfy { $0 <= 22 }, "\(s.reads)")
    }
}
