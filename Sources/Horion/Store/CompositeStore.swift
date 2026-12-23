import Foundation
import HorionKit

/// The base store (EventKit for iCloud, local and other calendars; the demo store in headless runs) plus one `GoogleStore` per connected
/// Google account (v4 Phase 8b, plan Q2 default). A Google account that macOS Calendar also syncs over CalDAV would show every event
/// twice: the base store's account with the same address is hidden while the Google account is connected.
/// Every call goes to the store that owns the calendar.
@MainActor
final class CompositeStore: CalendarStore {
    let base: CalendarStore
    private(set) var google: [GoogleStore] = []
    var onChange: (() -> Void)? { didSet { wire() } }

    init(base: CalendarStore, google: [GoogleStore] = []) {
        self.base = base
        self.google = google
        wire()
    }

    private func wire() {
        base.onChange = { [weak self] in self?.onChange?() }
        for g in google { g.onChange = { [weak self] in self?.onChange?() } }
    }

    func add(_ g: GoogleStore) {
        google.removeAll { $0.email.lowercased() == g.email.lowercased() }
        google.append(g)
        wire()
        onChange?()
    }

    func remove(email: String) {
        google.removeAll { $0.email.lowercased() == email.lowercased() }
        onChange?()
    }

    /// The calendars of this Mac (iCloud and others) are an extra: off, nothing of `base` shows.
    var showsBase = true

    /// Base-store accounts hidden because a connected Google account syncs them directly.
    var hiddenBaseAccounts: [CalendarAccount] {
        guard showsBase, !google.isEmpty else { return [] }
        return base.accounts.filter { a in google.contains { CalendarSources.isCopy(a, ofGoogle: $0.email, titles: Set($0.calendars.compactMap(\.summary))) } }
    }
    private var hiddenBaseCalendarIDs: Set<String> { Set(hiddenBaseAccounts.flatMap { $0.calendars.map(\.id) }) }

    /// A calendar that two Google accounts both have (shared between them) shows once: not from a signed-out account, else where it
    /// is the main calendar, else where it can be changed, else in the first account. `same`: every copy, by the id of the one kept.
    private var googleAccounts: (accounts: [CalendarAccount], same: [String: [CalendarInfo]], copies: Set<String>) {
        var accounts = google.flatMap(\.accounts)
        guard google.count > 1 else { return (accounts, [:], []) }
        var byID: [String: [(rank: Int, cal: CalendarInfo)]] = [:]
        for (g, a) in zip(google, accounts) {
            for c in a.calendars {
                byID[g.googleCalendar(c.id) ?? c.id, default: []].append(((g.needsReconnect ? 0 : 4) + (c.isDefault ? 2 : 0) + (c.isWritable ? 1 : 0), c))
            }
        }
        var same: [String: [CalendarInfo]] = [:], copies: Set<String> = []
        for list in byID.values where list.count > 1 {
            let top = list.map(\.rank).max(), kept = list.first { $0.rank == top }!.cal
            same[kept.id] = list.map(\.cal)
            copies.formUnion(list.map(\.cal.id).filter { $0 != kept.id })
        }
        for a in accounts.indices { accounts[a].calendars.removeAll { copies.contains($0.id) } }
        return (accounts, same, copies)
    }
    /// The copies of a calendar that several accounts have, by the id of the one that shows.
    var sameCalendars: [String: [CalendarInfo]] { googleAccounts.same }
    private func googleEvents(_ read: (GoogleStore) -> [CalendarEvent]) -> [CalendarEvent] {
        let copies = googleAccounts.copies, all = google.flatMap(read)
        return copies.isEmpty ? all : all.filter { !copies.contains($0.calendarID) }
    }

    private func owner(_ calendarID: String) -> CalendarStore {
        google.first { $0.googleCalendar(calendarID) != nil } ?? base
    }

    // MARK: CalendarStore

    var accounts: [CalendarAccount] {
        let hidden = Set(hiddenBaseAccounts.map(\.id))
        return (showsBase ? base.accounts.filter { !hidden.contains($0.id) } : []) + googleAccounts.accounts
    }
    var teammates: [Teammate] { base.teammates }
    /// A connected Google account is enough to use the app: no EventKit access needed for it.
    var authorization: StoreAuthorization { google.isEmpty && showsBase ? base.authorization : .authorized }
    var defaultCalendarID: String? {
        // never a hidden calendar when there is another one: a new event would vanish as soon as it is saved
        let mac = showsBase ? base.defaultCalendarID.flatMap { hiddenBaseCalendarIDs.contains($0) ? nil : $0 } : nil
        let all = [mac].compactMap { $0 } + google.compactMap(\.defaultCalendarID).filter { !googleAccounts.copies.contains($0) }
        return all.first { !hiddenCalendarIDs.contains($0) } ?? all.first
    }
    var canEditParticipants: Bool { base.canEditParticipants || !google.isEmpty }
    var canSendUpdates: Bool { base.canSendUpdates || !google.isEmpty }
    var canRespond: Bool { base.canRespond || !google.isEmpty }
    var coalescesTextEdits: Bool { base.coalescesTextEdits || !google.isEmpty }
    var searchCorpusIsAsync: Bool { base.searchCorpusIsAsync }
    var isDemo: Bool { base.isDemo }

    func canSendUpdates(calendarID: String) -> Bool { owner(calendarID).canSendUpdates(calendarID: calendarID) }
    func canRespond(calendarID: String) -> Bool { owner(calendarID).canRespond(calendarID: calendarID) }
    func canEditParticipants(calendarID: String) -> Bool { owner(calendarID).canEditParticipants(calendarID: calendarID) }
    func canCreateMeetLinks(calendarID: String) -> Bool { owner(calendarID).canCreateMeetLinks(calendarID: calendarID) }
    func canUndoSeriesDelete(calendarID: String) -> Bool { owner(calendarID).canUndoSeriesDelete(calendarID: calendarID) }

    func requestAccess() async { await base.requestAccess() }
    func refresh() { if showsBase { base.refresh() }; for g in google { g.refresh() } }

    /// Base events that a connected Google account also brings: the accounts with the same address (the rule above, a fallback
    /// since EventKit names a CalDAV source after the address only by habit), and any event whose iCalUID (EventKit's external
    /// identifier) a Google calendar has.
    private func visible(_ list: [CalendarEvent]) -> [CalendarEvent] {
        guard !google.isEmpty, !list.isEmpty else { return list }
        let hidden = hiddenBaseCalendarIDs
        let uids = googleUIDs
        return list.filter { !hidden.contains($0.calendarID) && !($0.externalID.map(uids.contains) ?? false) }
    }
    private var googleUIDs: Set<String> {
        let off = hiddenCalendarIDs.union(googleAccounts.copies)
        return Set(google.flatMap { $0.externalIDs(hiding: off) })
    }
    /// The calendars the user hid (`AppModel`): their Google events do not hide the EventKit copies.
    var hiddenCalendarIDs: Set<String> = []

    func events(in range: DateInterval) -> [CalendarEvent] {
        let b = showsBase ? visible(base.events(in: range)) : []
        return google.isEmpty ? b : b + googleEvents { $0.events(in: range) }
    }
    /// The events I can answer: Google's (EventKit cannot write a reply).
    func answerableEvents(in range: DateInterval) -> [CalendarEvent] { googleEvents { $0.events(in: range) } }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { base.teammateEvents(email, in: range) }
    func searchCorpus(around date: Date) -> [CalendarEvent] { (showsBase ? visible(base.searchCorpus(around: date)) : []) + googleEvents { $0.searchCorpus(around: date) } }
    func loadSearchCorpus(around date: Date) async -> [CalendarEvent] {
        let b = showsBase ? await base.loadSearchCorpus(around: date) : []
        return visible(b) + googleEvents { $0.searchCorpus(around: date) }
    }

    func create(_ event: CalendarEvent) throws -> CalendarEvent { try owner(event.calendarID).create(event) }
    func update(_ event: CalendarEvent, span: EditSpan) throws -> CalendarEvent { try route(event).update(event, span: span) }
    func delete(_ event: CalendarEvent, span: EditSpan) throws { try route(event).delete(event, span: span) }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { try owner(event.calendarID).create(event, notify: notify) }
    func update(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws -> CalendarEvent { try route(event).update(event, span: span, notify: notify) }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { try route(event).delete(event, span: span, notify: notify) }
    func send(_ edited: CalendarEvent, base: CalendarEvent, span: EditSpan, notify: Bool, done: @escaping @MainActor (String?) -> Void) throws {
        try route(edited).send(edited, base: base, span: span, notify: notify, done: done)
    }
    func series(of event: CalendarEvent) -> [CalendarEvent] { route(event).series(of: event) }
    func repeats(_ event: CalendarEvent) -> Bool { route(event).repeats(event) }
    func loadRecurrence(_ event: CalendarEvent) { route(event).loadRecurrence(event) }
    func hasOccurrencesAround(_ event: CalendarEvent, after: Bool) -> Bool { route(event).hasOccurrencesAround(event, after: after) }
    func restoresDeletedSeries(calendarID: String) -> Bool { owner(calendarID).restoresDeletedSeries(calendarID: calendarID) }
    func restoreDeletedSeries(_ event: CalendarEvent) { route(event).restoreDeletedSeries(event) }

    /// An existing event belongs to the store whose id it carries (a move to another calendar is that store's business).
    private func route(_ e: CalendarEvent) -> CalendarStore {
        google.first { e.id.hasPrefix("google:\($0.email)/") } ?? owner(e.calendarID)
    }
}
