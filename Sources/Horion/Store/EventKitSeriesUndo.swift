import EventKit
import HorionKit

/// A series of this Mac's calendars as it was before a change or a delete, for the undo.
struct EventKitSeries {
    let title: String?, location: String?, notes: String?, url: URL?
    let isAllDay: Bool, start: Date, end: Date, timeZone: TimeZone?
    let availability: EKEventAvailability, calendarID: String?
    let alarms: [EKAlarm], rules: [EKRecurrenceRule]

    init(_ e: EKEvent) {
        title = e.title; location = e.location; notes = e.notes; url = e.url
        isAllDay = e.isAllDay; start = e.startDate; end = e.endDate; timeZone = e.timeZone
        availability = e.availability; calendarID = e.calendar?.calendarIdentifier
        alarms = (e.alarms ?? []).compactMap { $0.copy() as? EKAlarm }
        rules = (e.recurrenceRules ?? []).compactMap { $0.copy() as? EKRecurrenceRule }
    }

    func make(in store: EKEventStore) -> EKEvent? {
        guard let cal = calendarID.flatMap({ store.calendar(withIdentifier: $0) }) else { return nil }
        let e = EKEvent(eventStore: store)
        e.calendar = cal
        putBackWords(onto: e)
        e.isAllDay = isAllDay; e.startDate = start; e.endDate = end; e.timeZone = timeZone
        e.recurrenceRules = rules.compactMap { $0.copy() as? EKRecurrenceRule }
        return e
    }

    /// Only the words, and only what differs: not the time and the rule, as macOS does not tell what new ones do to days changed alone.
    func putBackWords(onto e: EKEvent) {
        if e.title != title { e.title = title }
        if e.location != location { e.location = location }
        if e.notes != notes { e.notes = notes }
        if e.url != url { e.url = url }
        if e.availability != availability { e.availability = availability }
        if (e.alarms ?? []).map(\.relativeOffset) != alarms.map(\.relativeOffset) { e.alarms = alarms.compactMap { $0.copy() as? EKAlarm } }
    }
}

/// What the main thread tells `writer` while a delete waits there: its undo came first, or the app quits.
final class DeleteStops: @unchecked Sendable {
    private let lock = NSLock()
    private var undone: Set<UUID> = [], quits = false
    func undo(_ token: UUID) { lock.withLock { _ = undone.insert(token) } }
    func quit() { lock.withLock { quits = true } }
    func isUndone(_ token: UUID) -> Bool { lock.withLock { undone.contains(token) } }
    /// The question whether undo is sure is not worth its time any more.
    func skipsCheck(_ token: UUID) -> Bool { lock.withLock { quits || undone.contains(token) } }
}

extension EventKitStore {
    /// Whether every day of a series is as its rule says. macOS does not tell what it does to days that were changed or taken out alone
    /// when the series changes, so undo is offered only without them. `days`: from the first one to `end`.
    nonisolated static func isRegular(_ rule: Recurrence?, first: Date, days: [(start: Date, detached: Bool)], end: Date, math: CalendarMath) -> Bool {
        guard let rule, rule.isHeld, !days.contains(where: \.detached) else { return false }
        return RepeatRules.starts(rule, first: first, through: end, math: math, cap: 1500).filter { $0 < end } == days.map(\.start).sorted()
    }

    /// Known without a list. With guests undo is not sure: the calendar's server can write to them. Nor is it for a series older than
    /// three years: macOS lists four years at most.
    nonisolated static func canBeRegular(_ master: EKEvent) -> Bool {
        master.attendees?.isEmpty != false && master.startDate.map { $0 > Date() - 3 * 365 * 86400 } == true
            && master.recurrenceRules?.first.map(convert)?.isHeld == true
    }

    /// Reads the series from its first day to a year ahead, up to four years of its calendar, a year at a time: never on the main thread.
    /// `stop`: nobody needs the answer any more.
    nonisolated static func isRegular(_ id: String, in store: EKEventStore, math: CalendarMath, stop: () -> Bool) -> Bool {
        dispatchPrecondition(condition: .notOnQueue(.main))
        guard let master = store.event(withIdentifier: id), canBeRegular(master), let first = master.startDate else { return false }
        let end = max(first, Date()) + 365 * 86400
        var days: [(start: Date, detached: Bool)] = [], from = first
        while from < end {
            if stop() { return false }
            let to = min(from + 365 * 86400, end)
            days += store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: master.calendar.map { [$0] }))
                .filter { $0.calendarItemIdentifier == master.calendarItemIdentifier && $0.startDate >= from && $0.startDate < to }
                .map { ($0.startDate, $0.isDetached) }
            from = to
        }
        return isRegular(master.recurrenceRules?.first.map(convert), first: first, days: days, end: end, math: math)
    }

    /// A change to "All events" can be undone when only words changed: the days on their own keep what they have, now and after the undo.
    /// For another time or rule the whole series would have to be read before the change.
    nonisolated static func onlyWords(_ e: CalendarEvent, was: CalendarEvent) -> Bool {
        (e.start, e.end, e.isAllDay, e.timeZoneID, e.calendarID) == (was.start, was.end, was.isAllDay, was.timeZoneID, was.calendarID) && e.recurrence == was.recurrence
    }

    /// Before "All events" is written.
    func remember(_ event: CalendarEvent, was: CalendarEvent, _ master: EKEvent) -> (id: UUID, master: String, before: EventKitSeries)? {
        guard Self.onlyWords(event, was: was), master.attendees?.isEmpty != false, let id = master.eventIdentifier else { return nil }
        return (UUID(), id, EventKitSeries(master))
    }

    /// The same series gets its old words.
    func putBack(_ c: (id: UUID, master: String, before: EventKitSeries)) -> Bool {
        seriesChanges.removeAll { $0.id == c.id }
        guard let master = store.event(withIdentifier: c.master) else { return false }
        c.before.putBackWords(onto: master)
        do { try Log.check(.store, "eventkit undo series", .id(c.master)) { try store.save(master, span: .futureEvents, commit: true) } } catch { store.reset(); return false }
        onChange?()
        return true
    }
}

extension EventKitStore {
    /// When EventKit refused the delete, the event is still there: a second one would be a copy.
    func restoreDeleted(_ event: CalendarEvent) throws -> CalendarEvent {
        if !deletes.contains(where: { $0.event.id == event.id }), let ek = ekEvent(event.id) { return convert(ek) }
        var single = event; single.recurrence = nil
        return try create(single, notify: false)
    }
}
