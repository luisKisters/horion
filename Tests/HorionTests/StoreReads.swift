import Foundation
@testable import Horion
@testable import HorionKit

/// The demo data behind a store that notes every read: the days of each `events(in:)`, and each load of the search corpus.
@MainActor
final class CountingStore: CalendarStore {
    let base = DemoStore()
    private(set) var reads: [Double] = []
    private(set) var corpusLoads = 0
    func reset() { reads = []; corpusLoads = 0 }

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
    func searchCorpus(around date: Date) -> [CalendarEvent] { corpusLoads += 1; return base.searchCorpus(around: date) }
    func create(_ event: CalendarEvent) throws -> CalendarEvent { try base.create(event) }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { try base.create(event, notify: notify) }
    func update(_ event: CalendarEvent, span: EditSpan) throws -> CalendarEvent { try base.update(event, span: span) }
    func delete(_ event: CalendarEvent, span: EditSpan) throws { try base.delete(event, span: span) }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { base.occurrence(of: event, after: after) }
    func restoreDeletedSeries(_ event: CalendarEvent) { base.restoreDeletedSeries(event) }
}

extension CalendarStore {
    /// Tests only: the app never lists a series.
    func series(of e: CalendarEvent) -> [CalendarEvent] {
        guard let sid = e.seriesID else { return [e] }
        return searchCorpus(around: e.start).filter { $0.seriesID == sid }
    }
}
