import Foundation
@testable import Horion
@testable import HorionKit

/// The demo data behind a store that notes every read: the days of each `events(in:)`.
@MainActor
final class CountingStore: CalendarStore {
    let base = DemoStore()
    private(set) var reads: [Double] = []
    func reset() { reads = [] }

    var accounts: [CalendarAccount] { base.accounts }
    var teammates: [Teammate] { base.teammates }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { base.defaultCalendarID }
    var canEditParticipants: Bool { true }
    var onChange: (() -> Void)? { get { base.onChange } set { base.onChange = newValue } }
    func requestAccess() async {}
    func refresh() {}
    func events(in range: DateInterval) -> [CalendarEvent] { reads.append(range.duration / 86400); return base.events(in: range) }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { try base.create(event, notify: notify) }
    func update(_ event: CalendarEvent, base from: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent {
        try base.update(event, base: from, span: span, notify: notify, done: done)
    }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { try base.delete(event, span: span, notify: notify) }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { base.occurrence(of: event, after: after) }
    var seriesChange: UUID? { base.seriesChange }
    func undoSeries(_ change: UUID) -> Bool { base.undoSeries(change) }
}

extension CalendarStore {
    /// Tests only: everything the store has. The app reads through `EventIndex`.
    func searchCorpus(around date: Date) -> [CalendarEvent] { events(in: DateInterval(start: .distantPast, end: .distantFuture)) }
    /// Tests only: the app never lists a series.
    func series(of e: CalendarEvent) -> [CalendarEvent] {
        guard let sid = e.seriesID else { return [e] }
        return searchCorpus(around: e.start).filter { $0.seriesID == sid }
    }
}
