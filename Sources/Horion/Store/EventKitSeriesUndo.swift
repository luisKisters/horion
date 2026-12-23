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
        putBack(onto: e)
        return e
    }

    /// Only what differs. `words`: not the time and the rule, as macOS does not tell what new ones do to days that were changed alone.
    func putBack(onto e: EKEvent, words: Bool = false) {
        if e.title != title { e.title = title }
        if e.location != location { e.location = location }
        if e.notes != notes { e.notes = notes }
        if e.url != url { e.url = url }
        if !words, e.isAllDay != isAllDay || e.startDate != start || e.endDate != end || e.timeZone != timeZone {
            e.isAllDay = isAllDay; e.startDate = start; e.endDate = end; e.timeZone = timeZone
        }
        if e.availability != availability { e.availability = availability }
        if (e.alarms ?? []).map(\.relativeOffset) != alarms.map(\.relativeOffset) { e.alarms = alarms.compactMap { $0.copy() as? EKAlarm } }
        if !words, (e.recurrenceRules ?? []).map(EventKitStore.convert) != rules.map(EventKitStore.convert) { e.recurrenceRules = rules.compactMap { $0.copy() as? EKRecurrenceRule } }
    }
}

extension EventKitStore {
    /// Whether every day of a series is as its rule says. macOS does not tell what it does to days that were changed or taken out alone
    /// when the series changes, so undo is offered only without them. `days`: from the first one to `end`.
    nonisolated static func isRegular(_ rule: Recurrence?, first: Date, days: [(start: Date, detached: Bool)], end: Date, math: CalendarMath) -> Bool {
        guard let rule, rule.isHeld, !days.contains(where: \.detached) else { return false }
        return RepeatRules.starts(rule, first: first, through: end, math: math).filter { $0 < end } == days.map(\.start).sorted()
    }

    /// Looks at the series from its first day to a year ahead. A series that is older than three years is not sure: macOS lists four
    /// years at most. With guests it is not sure either: the calendar's server can write to them.
    func isRegular(_ master: EKEvent) -> Bool {
        guard let first = master.startDate, master.attendees?.isEmpty != false, first > Date() - 3 * 365 * 86400 else { return false }
        let end = max(first, Date()) + 365 * 86400
        let all = store.events(matching: store.predicateForEvents(withStart: first, end: end, calendars: master.calendar.map { [$0] }))
            .filter { $0.calendarItemIdentifier == master.calendarItemIdentifier && $0.startDate >= first && $0.startDate < end }
        return Self.isRegular(master.recurrenceRules?.first.map(Self.convert), first: first, days: all.map { ($0.startDate, $0.isDetached) }, end: end, math: math)
    }

    /// Before "All events" is written. Only words changed: the days on their own keep what they have, now and after the undo.
    func remember(_ event: CalendarEvent, was: CalendarEvent, _ master: EKEvent) -> (id: UUID, master: String, before: EventKitSeries, words: Bool)? {
        let words = was.start == event.start && was.end == event.end && was.isAllDay == event.isAllDay && was.recurrence == event.recurrence
        guard was.calendarID == event.calendarID, words ? master.attendees?.isEmpty != false : isRegular(master), let id = master.eventIdentifier else { return nil }
        return (UUID(), id, EventKitSeries(master), words)
    }

    /// The same series gets its old values.
    func putBack(_ c: (id: UUID, master: String, before: EventKitSeries, words: Bool)) -> Bool {
        seriesChanges.removeAll { $0.id == c.id }
        // a day can have been changed alone since, on another device
        guard let master = store.event(withIdentifier: c.master), c.words || isRegular(master) else { return false }
        c.before.putBack(onto: master, words: c.words)
        do { try Log.check(.store, "eventkit undo series", .id(c.master)) { try store.save(master, span: .futureEvents, commit: true) } } catch { store.reset(); return false }
        onChange?()
        return true
    }
}
