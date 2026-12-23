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
        // "Connect again" keeps the account's place: the first one gives the default calendar
        if let i = google.firstIndex(where: { $0.email.lowercased() == g.email.lowercased() }) { google[i] = g } else { google.append(g) }
        if let shown { g.shows(shown) }
        wire()
        onChange?()
    }

    private var shown: DateInterval?
    func shows(_ range: DateInterval) { shown = range; for g in google { g.shows(range) } }

    func remove(email: String) {
        google.removeAll { $0.email.lowercased() == email.lowercased() }
        onChange?()
    }

    /// The calendars of this Mac (iCloud and others) are an extra: off, nothing of `base` shows.
    var showsBase = true

    /// Base-store accounts hidden because a connected Google account syncs them directly.
    var hiddenBaseAccounts: [CalendarAccount] {
        guard showsBase, !google.isEmpty else { return [] }
        return base.accounts.filter { a in
            // only once Google's events are here: until then macOS shows them (first sync, offline)
            google.contains { $0.isComplete && CalendarSources.isCopy(a, ofGoogle: $0.email, titles: Set($0.calendars.flatMap { [$0.title, $0.summary ?? ""] })) }
        }
    }
    private var hiddenBaseCalendarIDs: Set<String> { Set(hiddenBaseAccounts.flatMap { $0.calendars.map(\.id) }) }

    /// A calendar that two Google accounts both have (shared between them) shows once: not from an account without its events yet or a signed-out one, else where it
    /// is the main calendar, else where it can be changed, else in the first account. `same`: every copy, by the id of the one kept.
    private var googleAccounts: (accounts: [CalendarAccount], same: [String: [CalendarInfo]], copies: Set<String>) {
        var accounts = google.flatMap(\.accounts)
        guard google.count > 1 else { return (accounts, [:], []) }
        var byID: [String: [(rank: Int, cal: CalendarInfo)]] = [:]
        for (g, a) in zip(google, accounts) {
            for c in a.calendars {
                let id = g.googleCalendar(c.id) ?? c.id
                byID[id, default: []].append(((g.hasSynced(id) ? 8 : 0) + (g.needsReconnect ? 0 : 4) + (c.isDefault ? 2 : 0) + (c.isWritable ? 1 : 0) - (g.calendars.first { $0.id == id }?.isBusyOnly == true ? 1 : 0), c))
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
    var readsInBackground: Bool { base.readsInBackground }
    var isDemo: Bool { base.isDemo }

    func canSendUpdates(calendarID: String) -> Bool { owner(calendarID).canSendUpdates(calendarID: calendarID) }
    func canRespond(calendarID: String) -> Bool { owner(calendarID).canRespond(calendarID: calendarID) }
    func canEditParticipants(calendarID: String) -> Bool { owner(calendarID).canEditParticipants(calendarID: calendarID) }
    func canCreateMeetLinks(calendarID: String) -> Bool { owner(calendarID).canCreateMeetLinks(calendarID: calendarID) }
    func defaultReminders(calendarID: String, allDay: Bool) -> [Int] { owner(calendarID).defaultReminders(calendarID: calendarID, allDay: allDay) }

    func requestAccess() async { await base.requestAccess() }
    func timeZoneChanged(to zone: TimeZone) { base.timeZoneChanged(to: zone); for g in google { g.timeZoneChanged(to: zone) } }
    func refresh() { if showsBase { base.refresh() }; for g in google { g.refresh() } }

    /// Base events that a connected Google account also brings: the accounts with the same address (the rule above, a fallback
    /// since EventKit names a CalDAV source after the address only by habit), and any event whose iCalUID (EventKit's external
    /// identifier) a Google calendar has.
    private func visible(_ list: [CalendarEvent]) -> [CalendarEvent] {
        guard !google.isEmpty, !list.isEmpty else { return list }
        let hidden = hiddenBaseCalendarIDs
        let off = hiddenCalendarIDs.union(googleAccounts.copies)
        return list.filter { e in !hidden.contains(e.calendarID) && !(e.externalID.map { uid in google.contains { $0.has(externalID: uid, hiding: off) } } ?? false) }
    }
    /// The calendars the user hid (`AppModel`): their Google events do not hide the EventKit copies.
    var hiddenCalendarIDs: Set<String> = []

    func events(in range: DateInterval) -> [CalendarEvent] {
        let b = showsBase ? visible(base.events(in: range)) : []
        return google.isEmpty ? b : b + googleEvents { $0.events(in: range) }
    }
    /// The events I can answer: Google's (EventKit cannot write a reply).
    func answerableEvents(in range: DateInterval) -> [CalendarEvent] { googleEvents { $0.events(in: range) } }
    /// New invitations since the last call: by iCalUID, the calendar.
    func takeNewInvitations() -> [String: String] {
        google.reduce(into: [:]) { $0.merge($1.newInvitations) { a, _ in a }; $1.newInvitations = [:] }
    }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { base.teammateEvents(email, in: range) }
    func loadEvents(in range: DateInterval) async -> [CalendarEvent] {
        let b = showsBase ? await base.loadEvents(in: range) : []
        return visible(b) + googleEvents { $0.events(in: range) }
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
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { route(event).occurrence(of: event, after: after) }
    func repeats(_ event: CalendarEvent) -> Bool { route(event).repeats(event) }
    func loadRecurrence(_ event: CalendarEvent) { route(event).loadRecurrence(event) }
    /// Not into another calendar when its account was removed.
    func restoreDeleted(_ event: CalendarEvent) throws -> CalendarEvent {
        let s = route(event)
        if event.id.hasPrefix("google:"), !(s is GoogleStore) { throw GoogleStore.NotGoogle() }
        return try s.restoreDeleted(event)
    }
    func finishWrites() { base.finishWrites() }
    func restoreDeletedSeries(_ event: CalendarEvent) { route(event).restoreDeletedSeries(event) }

    /// An existing event belongs to the store whose id it carries (a move to another calendar is that store's business).
    private func route(_ e: CalendarEvent) -> CalendarStore {
        google.first { e.id.hasPrefix("google:\($0.email)/") } ?? owner(e.calendarID)
    }
}
