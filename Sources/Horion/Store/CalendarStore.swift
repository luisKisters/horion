import Foundation
import HorionKit

enum StoreAuthorization: Equatable { case authorized, notDetermined, denied }

/// Which occurrences of a recurring event an edit or delete applies to.
enum EditSpan { case this, future, all }

@MainActor
protocol CalendarStore: AnyObject {
    var accounts: [CalendarAccount] { get }
    var teammates: [Teammate] { get }
    var authorization: StoreAuthorization { get }
    var defaultCalendarID: String? { get }
    /// EventKit cannot add attendees; the inspector shows them read-only and says so.
    var canEditParticipants: Bool { get }
    /// The store can tell guests about a change or not (Google `sendUpdates=all|none`): the editor holds edits to events with guests
    /// until "Send update" or "Save without sending", and asks before deleting. EventKit cannot choose: a plain Save.
    var canSendUpdates: Bool { get }
    /// The store writes my reply (Going?). EventKit cannot: Going? is read-only.
    var canRespond: Bool { get }
    var onChange: (() -> Void)? { get set }
    /// True when every save is a network sync (EventKit): the model debounces text edits.
    var coalescesTextEdits: Bool { get }
    /// Reading takes a while (EventKit): `EventIndex` then reads with `loadEvents`, and at once only what is on screen.
    var readsInBackground: Bool { get }

    func requestAccess() async
    /// Cmd-R: asks the system to re-sync remote sources (Google, iCloud) and reloads.
    func refresh()
    /// The Mac is in another time zone now: all-day events begin at other instants. The caller reads the events again.
    func timeZoneChanged(to zone: TimeZone)
    func events(in range: DateInterval) -> [CalendarEvent]
    /// The days on screen, with their margins: a store that keeps only some years loads what is missing there, then reports a change.
    func shows(_ range: DateInterval)
    /// The same as `events(in:)`, off the main thread.
    func loadEvents(in range: DateInterval) async -> [CalendarEvent]
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent]
    /// `notify`: guests get the invitation, the update or the cancellation by email. Stores that cannot choose ignore it.
    @discardableResult func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent
    /// `base`: the event as it was when the edit began. Only what differs from it is written, so changes that others made since stay.
    /// Nil: the store's copy now. `done` gets nil once the store took it (Google: once Google answered), or the reason why not.
    @discardableResult func update(_ event: CalendarEvent, base: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws
    /// The series' next occurrence after this one, or the one before it. It is asked on a key press and before a dialog draws, so
    /// a store looks only as far as the rule needs. No call lists a whole series.
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent?
    /// Whether the event has other occurrences (the delete question).
    func repeats(_ event: CalendarEvent) -> Bool
    /// Set by each update and delete: the change to "All events" or "This and following" that it was, when it can surely be undone.
    /// (`EventKitStore` may take it back after a delete: `onNoUndo`.)
    var seriesChange: UUID? { get }
    /// The series gets back its first event, rule and days as they were: the same series, and nobody gets an email. False: not known.
    func undoSeries(_ change: UUID) -> Bool
    /// Undo of the delete of one event. Nobody gets an email. It may have another id.
    func restoreDeleted(_ event: CalendarEvent) throws -> CalendarEvent
    /// Before the app quits: returns once every change is saved.
    func finishWrites()
    /// The capabilities above for one calendar: a `CompositeStore` mixes EventKit (no) and Google (yes) calendars.
    func canSendUpdates(calendarID: String) -> Bool
    func canRespond(calendarID: String) -> Bool
    /// An event of the first calendar can move to the second: not from one account's store to another's.
    func canMove(from: String, to: String) -> Bool
    func canEditParticipants(calendarID: String) -> Bool
    /// Google makes a new Meet link (`conferenceData.createRequest`); the demo makes one up.
    func canCreateMeetLinks(calendarID: String) -> Bool
    /// The reminders a new event in this calendar gets. Google has them per calendar; macOS does not say, so 10 min before, or none
    /// for a whole day.
    func defaultReminders(calendarID: String, allDay: Bool) -> [Int]
    /// The in-memory demo store (made-up call links, demo place suggestions, teammate overlays).
    var isDemo: Bool { get }
    /// Google instances do not carry their series' rule: the store reads it (the Repeat row asks), then reports a change.
    func loadRecurrence(_ event: CalendarEvent)
}

extension CalendarStore {
    func timeZoneChanged(to zone: TimeZone) {}
    func shows(_ range: DateInterval) {}
    var coalescesTextEdits: Bool { false }
    var readsInBackground: Bool { false }
    var canSendUpdates: Bool { false }
    var canRespond: Bool { false }
    var isDemo: Bool { false }
    func loadRecurrence(_ event: CalendarEvent) {}
    func finishWrites() {}
    var seriesChange: UUID? { nil }
    func undoSeries(_ change: UUID) -> Bool { false }
    /// It comes back as a single event: with its series' rule, a store would make a second series.
    func restoreDeleted(_ event: CalendarEvent) throws -> CalendarEvent {
        var single = event; single.recurrence = nil
        return try create(single)
    }
    func canSendUpdates(calendarID: String) -> Bool { canSendUpdates }
    func canRespond(calendarID: String) -> Bool { canRespond }
    func canMove(from: String, to: String) -> Bool { true }
    func canEditParticipants(calendarID: String) -> Bool { canEditParticipants }
    func canCreateMeetLinks(calendarID: String) -> Bool { isDemo }
    func defaultReminders(calendarID: String, allDay: Bool) -> [Int] { allDay ? [] : [10] }
    func repeats(_ event: CalendarEvent) -> Bool { occurrence(of: event, after: true) != nil || occurrence(of: event, after: false) != nil }
    /// Short forms: nobody is told. No store has its own.
    @discardableResult func create(_ event: CalendarEvent) throws -> CalendarEvent { try create(event, notify: false) }
    @discardableResult func update(_ event: CalendarEvent, span: EditSpan, notify: Bool = false) throws -> CalendarEvent {
        try update(event, base: nil, span: span, notify: notify, done: nil)
    }
    func loadEvents(in range: DateInterval) async -> [CalendarEvent] { events(in: range) }
    func calendar(_ id: String) -> CalendarInfo? {
        for a in accounts { if let c = a.calendars.first(where: { $0.id == id }) { return c } }
        return nil
    }
    var allCalendars: [CalendarInfo] { accounts.flatMap(\.calendars) }
}

extension Sequence<CalendarEvent> {
    /// The occurrence next to `e` in its series: the first one after it, or the last one before it.
    func occurrence(of e: CalendarEvent, after: Bool) -> CalendarEvent? {
        guard let sid = e.seriesID else { return nil }
        let near = lazy.filter { $0.seriesID == sid && $0.id != e.id && (after ? $0.start > e.start : $0.start < e.start) }
        return after ? near.min { $0.start < $1.start } : near.max { $0.start < $1.start }
    }
}

extension EditSpan {
    /// Whether an edit or delete of `target` with this span takes in `e`.
    func covers(_ e: CalendarEvent, of target: CalendarEvent) -> Bool {
        e.id == target.id || self != .this && target.seriesID != nil && e.seriesID == target.seriesID && (self == .all || e.start >= target.start)
    }
}
