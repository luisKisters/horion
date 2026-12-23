import Foundation
import EventKit
import HorionKit

/// Real calendars via EventKit. Google accounts added in System Settings > Internet Accounts (CalDAV), iCloud and
/// "On My Mac" all show up here. This file only copies fields between EventKit and HorionKit values; grouping,
/// colors and status decisions live in `EventKitMapping` (tested).
@MainActor
final class EventKitStore: CalendarStore {
    private let store = EKEventStore()
    private var math: CalendarMath
    private(set) var accounts: [CalendarAccount] = []
    var teammates: [Teammate] { [] }
    var onChange: (() -> Void)?
    let canEditParticipants = false
    var coalescesTextEdits: Bool { true }
    var readsInBackground: Bool { true }
    private var observer: NSObjectProtocol?
    /// A delete that failed in the background (the events are back on the grid).
    var onError: ((String) -> Void)?
    private let writer = Writer(), reader = Reader()
    /// Deletes, newest last: while the delete or its undo is on `writer` (`pending`), its events stay hidden here.
    private var deletes: [DeleteRecord] = []
    /// Background saves still running (tests wait for none).
    private(set) var inFlight = 0

    var authorization: StoreAuthorization {
        switch EKEventStore.authorizationStatus(for: .event) {
        case .fullAccess: .authorized
        case .notDetermined: .notDetermined
        default: .denied
        }
    }

    var defaultCalendarID: String? { authorization == .authorized ? store.defaultCalendarForNewEvents?.calendarIdentifier : nil }

    init(math: CalendarMath = .system) {
        self.math = math
        observer = NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reloadCalendars()
                self?.onChange?()
            }
        }
        if authorization == .authorized { reloadCalendars() }
    }

    func requestAccess() async {
        do { let granted = try await store.requestFullAccessToEvents(); Log.notice(.store, "eventkit access", .flag("granted", granted)) }
        catch { Log.error(.store, "eventkit access failed", .error(error)) }
        reloadCalendars()
        onChange?()
    }

    func timeZoneChanged(to zone: TimeZone) { math.calendar.timeZone = zone }

    func refresh() {
        store.refreshSourcesIfNecessary()
        reloadCalendars()
        onChange?()
    }

    // MARK: Calendars

    private func reloadCalendars() {
        guard authorization == .authorized else { accounts = []; return }
        let cals = store.calendars(for: .event)
        var rawSources: [String: RawSource] = [:]
        var rawCals: [RawCalendar] = []
        for c in cals {
            guard let s = c.source else { continue }
            rawSources[s.sourceIdentifier] = RawSource(id: s.sourceIdentifier, title: s.title, type: Self.map(s.sourceType))
            let rgb = (c.color ?? .gray).usingColorSpace(.sRGB)
            rawCals.append(RawCalendar(id: c.calendarIdentifier, sourceID: s.sourceIdentifier, title: c.title, type: Self.map(c.type),
                                       red: Double(rgb?.redComponent ?? 0.5), green: Double(rgb?.greenComponent ?? 0.5), blue: Double(rgb?.blueComponent ?? 0.5),
                                       allowsContentModifications: c.allowsContentModifications))
        }
        accounts = EventKitMapping.accounts(sources: Array(rawSources.values), calendars: rawCals, defaultCalendarID: store.defaultCalendarForNewEvents?.calendarIdentifier)
    }

    nonisolated static func map(_ t: EKSourceType) -> RawSourceType {
        switch t {
        case .local: .local
        case .exchange: .exchange
        case .calDAV: .calDAV
        case .mobileMe: .mobileMe
        case .subscribed: .subscribed
        case .birthdays: .birthdays
        @unknown default: .local
        }
    }
    nonisolated static func map(_ t: EKCalendarType) -> RawCalendarType {
        switch t {
        case .local: .local
        case .calDAV: .calDAV
        case .exchange: .exchange
        case .subscription: .subscription
        case .birthday: .birthday
        @unknown default: .local
        }
    }
    nonisolated static func raw(_ a: EKAlarm) -> RawAlarm { RawAlarm(relativeOffset: a.relativeOffset, isAbsolute: a.absoluteDate != nil) }

    nonisolated static func raw(_ p: EKParticipant) -> RawParticipant {
        let mail = p.url.absoluteString.replacingOccurrences(of: "mailto:", with: "")
        let role: RawParticipantRole = switch p.participantRole {
        case .required: .required
        case .optional: .optional
        case .chair: .chair
        case .nonParticipant: .nonParticipant
        default: .unknown
        }
        let kind: RawParticipantKind = switch p.participantType {
        case .person: .person
        case .room: .room
        case .resource: .resource
        case .group: .group
        default: .unknown
        }
        return RawParticipant(name: p.name, email: mail.contains("@") ? mail : nil, isCurrentUser: p.isCurrentUser, role: role,
                              status: map(p.participantStatus), kind: kind)
    }

    nonisolated static func map(_ s: EKParticipantStatus) -> RawParticipantStatus {
        switch s {
        case .unknown: .unknown
        case .pending: .pending
        case .accepted: .accepted
        case .declined: .declined
        case .tentative: .tentative
        case .delegated: .delegated
        case .completed: .completed
        case .inProcess: .inProcess
        @unknown default: .unknown
        }
    }

    // MARK: Reading

    func events(in range: DateInterval) -> [CalendarEvent] {
        guard authorization == .authorized else { return [] }
        let p = store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil)
        return visible(store.events(matching: p).map(convert))
    }

    /// What EventKit returned, minus the deletes it has not saved yet.
    private func visible(_ evs: [CalendarEvent], _ before: [DeleteRecord] = []) -> [CalendarEvent] {
        let open = before + deletes.filter(\.pending)
        return open.isEmpty ? evs : evs.filter { e in !open.contains { $0.span.covers(e, of: $0.event) } }
    }

    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] {
        events(in: range).filter { e in e.attendees.contains { $0.email.lowercased() == email.lowercased() } }
    }

    /// On `reader`'s queue with its own `EKEventStore`; the ids are the same, so its events can be edited here.
    func loadEvents(in range: DateInterval) async -> [CalendarEvent] {
        guard authorization == .authorized else { return [] }
        let open = deletes.filter(\.pending)      // one of them may be saved, and off the list, before the answer is here
        let evs = await withCheckedContinuation { c in
            reader.queue.async { [reader, math] in c.resume(returning: reader.events(in: range, math: math)) }
        }
        return visible(evs, open)
    }

    /// From the rule alone. `seriesID` is only set when the event has recurrence rules.
    func repeats(_ event: CalendarEvent) -> Bool {
        event.seriesID != nil && event.recurrence?.original.contains { $0.split(separator: ";").contains("COUNT=1") } != true
    }

    /// Reads one rule period away on the event's own calendar, then twice as far each time: up to the rule's end or the series'
    /// first event, and never more than a year (or two periods of a longer rule).
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? {
        guard let sid = event.seriesID, authorization == .authorized else { return nil }
        let day = 86_400.0
        let unit: Double = switch event.recurrence?.frequency { case .daily: 1; case .weekly, nil: 7; case .monthly: 31; case .yearly: 366 }
        var width = (unit * Double(max(event.recurrence?.interval ?? 1, 1)) + 1) * day
        let edge = after ? event.recurrence?.until.map { $0.timeIntervalSince(event.start) + day }
                         : store.event(withIdentifier: sid)?.startDate.map { event.start.timeIntervalSince($0) }
        let reach = min(max(width * 2, 366 * day), edge ?? .infinity)
        let cals = store.calendar(withIdentifier: event.calendarID).map { [$0] }
        var near = 0.0
        while near < reach {
            let far = min(near + width, reach)
            let from = event.start.addingTimeInterval(after ? near : -far), to = event.start.addingTimeInterval(after ? far : -near)
            let found = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: cals)).filter { Self.baseID($0) == sid }
            if let hit = visible(found.map(convert)).occurrence(of: event, after: after) { return hit }
            near = far; width *= 2
        }
        return nil
    }

    /// The EventKit event behind one of our ids ("<identifier>@<start>"), read again each time: nothing is kept between calls.
    private func ekEvent(_ id: String) -> EKEvent? {
        guard let (_, start) = EventKitMapping.parts(id, math: math) else { return nil }
        let p = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(2), calendars: nil)
        return store.events(matching: p).first { Self.id($0, math: math) == id }
    }
    nonisolated private static func id(_ ev: EKEvent, math: CalendarMath) -> String { EventKitMapping.id(baseID(ev), start: ev.startDate, isAllDay: ev.isAllDay, math: math) }
    nonisolated private static func baseID(_ ev: EKEvent) -> String { ev.eventIdentifier ?? ev.calendarItemIdentifier }

    private func convert(_ ev: EKEvent) -> CalendarEvent { Self.makeEvent(ev, math: math) }

    nonisolated static func makeEvent(_ ev: EKEvent, math: CalendarMath) -> CalendarEvent {
        let baseID = baseID(ev)
        let id = id(ev, math: math)
        let attendees = EventKitMapping.attendees((ev.attendees ?? []).map(Self.raw), organizer: ev.organizer.map(Self.raw))
        let mine = (ev.attendees ?? []).first(where: { $0.isCurrentUser }).map { Self.map($0.participantStatus) }
        let status = EventKitMapping.responseStatus(myStatus: mine, iAmOrganizer: ev.organizer?.isCurrentUser == true,
                                                    eventTentative: ev.status == .tentative, eventCanceled: ev.status == .canceled)
        var start = ev.startDate ?? Date(), end = ev.endDate ?? start
        if ev.isAllDay {
            start = math.startOfDay(start)
            end = math.addDays(math.startOfDay(end.addingTimeInterval(-1)), 1)
            if end <= start { end = math.addDays(start, 1) }
        }
        let cal = ev.calendar
        var e = CalendarEvent(
            id: id, seriesID: ev.hasRecurrenceRules ? baseID : nil, calendarID: cal?.calendarIdentifier ?? "",
            title: ev.title ?? "", start: start, end: end, isAllDay: ev.isAllDay,
            status: status,
            location: ev.location ?? "", notes: ev.notes ?? "", recurrence: ev.recurrenceRules?.first.flatMap(Self.convert),
            attendees: attendees, conferencing: ev.url?.absoluteString ?? "",
            reminders: EventKitMapping.reminders(alarms: (ev.alarms ?? []).map(Self.raw)),
            availability: ev.availability == .free ? .free : .busy, visibility: .standard,
            timeZoneID: ev.timeZone?.identifier ?? math.timeZone.identifier)
        e.externalID = CalendarSources.sharedID(ev.calendarItemExternalIdentifier)
        return e
    }

    nonisolated static func convert(_ r: EKRecurrenceRule) -> Recurrence {
        let f: Recurrence.Frequency
        switch r.frequency { case .daily: f = .daily; case .weekly: f = .weekly; case .monthly: f = .monthly; case .yearly: f = .yearly; @unknown default: f = .weekly }
        var x = Recurrence(frequency: f, interval: r.interval, weekdays: (r.daysOfTheWeek ?? []).map { $0.dayOfTheWeek.rawValue }, until: r.recurrenceEnd?.endDate)
        // what the fields cannot hold (a count, "first Monday", days of the month ...): kept as text, so the rule is read-only
        var parts: [String] = []
        if let n = r.recurrenceEnd?.occurrenceCount, n > 0 { parts.append("COUNT=\(n)") }
        if let d = r.daysOfTheWeek, d.contains(where: { $0.weekNumber != 0 }) || (!d.isEmpty && (f != .weekly || !parts.isEmpty)) {
            let names = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]
            parts.append("BYDAY=" + d.map { ($0.weekNumber == 0 ? "" : "\($0.weekNumber)") + names[$0.dayOfTheWeek.rawValue - 1] }.joined(separator: ","))
        }
        for (k, v) in [("BYMONTHDAY", r.daysOfTheMonth), ("BYMONTH", r.monthsOfTheYear), ("BYWEEKNO", r.weeksOfTheYear),
                       ("BYYEARDAY", r.daysOfTheYear), ("BYSETPOS", r.setPositions)] {
            if let v, !v.isEmpty { parts.append(k + "=" + v.map { "\($0)" }.joined(separator: ",")) }
        }
        if !parts.isEmpty, r.interval > 1 { parts.append("INTERVAL=\(r.interval)") }
        if !parts.isEmpty, let u = x.until { parts.append("UNTIL=" + RRule.stamp(u)) }
        if !parts.isEmpty { x.original = ["RRULE:" + (["FREQ=" + f.rawValue.uppercased()] + parts).joined(separator: ";")] }
        return x
    }

    /// Back to EventKit (the Repeat menu): weekly rules name their days, an end is a date.
    nonisolated static func rule(_ r: Recurrence) -> EKRecurrenceRule {
        let f: EKRecurrenceFrequency = switch r.frequency { case .daily: .daily; case .weekly: .weekly; case .monthly: .monthly; case .yearly: .yearly }
        let days = r.frequency == .weekly ? r.weekdays.compactMap { EKWeekday(rawValue: $0).map { EKRecurrenceDayOfWeek($0) } } : []
        return EKRecurrenceRule(recurrenceWith: f, interval: r.interval, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil,
                                monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil,
                                end: r.until.map { EKRecurrenceEnd(end: $0) })
    }

    /// A rule from its line, also one that the fields of `Recurrence` cannot hold.
    nonisolated static func rule(line: String) -> EKRecurrenceRule {
        guard let r = RRule.parse(line) else { return rule(Recurrence(frequency: .weekly)) }
        let kv = Dictionary(RRule.parts(line).map { ($0.key, $0.value) }, uniquingKeysWith: { $1 }), simple = rule(r)
        func numbers(_ key: String) -> [NSNumber]? { kv[key]?.split(separator: ",").compactMap { Int($0).map { NSNumber(value: $0) } } }
        let days = kv["BYDAY"]?.split(separator: ",").compactMap { d in
            RRule.days.firstIndex(of: String(d.suffix(2))).flatMap { EKWeekday(rawValue: $0 + 1) }.map { EKRecurrenceDayOfWeek($0, weekNumber: Int(d.dropLast(2)) ?? 0) }
        }
        return EKRecurrenceRule(recurrenceWith: simple.frequency, interval: r.interval, daysOfTheWeek: days, daysOfTheMonth: numbers("BYMONTHDAY"), monthsOfTheYear: numbers("BYMONTH"),
                                weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: numbers("BYSETPOS"),
                                end: kv["COUNT"].flatMap(Int.init).map { EKRecurrenceEnd(occurrenceCount: $0) } ?? simple.recurrenceEnd)
    }

    // MARK: Writing

    @discardableResult
    func create(_ event: CalendarEvent) throws -> CalendarEvent {
        let ek = EKEvent(eventStore: store)
        ek.calendar = store.calendar(withIdentifier: event.calendarID) ?? store.defaultCalendarForNewEvents
        apply(event, to: ek)
        try Log.check(.store, "eventkit create", .id(event.id)) { try store.save(ek, span: .thisEvent, commit: true) }
        return convert(ek)
    }

    @discardableResult
    func update(_ event: CalendarEvent, span: EditSpan) throws -> CalendarEvent {
        guard let ek = ekEvent(event.id) else { throw EventGone() }
        if span == .all, let master = ek.eventIdentifier.flatMap({ store.event(withIdentifier: $0) }) {
            try apply(event, to: master, series: ek, first: convert(master).start)
            try Log.check(.store, "eventkit update", .id(event.id), .span(span)) { try store.save(master, span: .futureEvents, commit: true) }
            return convert(master)
        }
        if span == .future, ek.hasRecurrenceRules { try apply(event, to: ek, series: ek, first: nil) } else { apply(event, to: ek) }
        try Log.check(.store, "eventkit update", .id(event.id), .span(span)) { try store.save(ek, span: span == .this ? .thisEvent : .futureEvents, commit: true) }
        return convert(ek)
    }

    /// The events leave the grid at once; EventKit removes them on `writer`. A failure brings them back with a toast.
    func delete(_ event: CalendarEvent, span: EditSpan) throws {
        guard let ek = ekEvent(event.id) else { throw EventGone() }
        guard let ident = ek.eventIdentifier, let start = ek.startDate, let end = ek.endDate else {
            try Log.check(.store, "eventkit delete", .id(event.id), .span(.this)) { try store.remove(ek, span: .thisEvent, commit: true) }; return
        }
        let token = UUID()
        deletes.append(DeleteRecord(token: token, event: event, span: span, identifier: ident))
        if deletes.count > 100 { deletes.removeFirst(deletes.count - 100) }
        let target = Writer.Target(identifier: ident, start: start, end: end, calendarID: event.calendarID)
        write({ $0.delete(target, span: span, token: token) }) { store, ok in
            if let i = store.deletes.firstIndex(where: { $0.token == token }), !store.deletes[i].restoring {
                if ok { store.deletes[i].pending = false } else { store.deletes.remove(at: i) }
            }
            if !ok { store.onError?("Could not delete \u{201C}\(event.title.isEmpty ? "(No title)" : event.title)\u{201D}") }
        }
    }

    /// Undo of "All events" or "This and following": the series gets back its rule ("This and following") or is made again from
    /// the old series ("All events"; changed single occurrences come back as the rule has them).
    func restoreDeletedSeries(_ event: CalendarEvent) {
        guard let i = deletes.lastIndex(where: { $0.event.id == event.id && $0.span != .this }) else { return }
        // hidden until the series is back: else an undo during the delete would show it, lose it and show it again
        deletes[i].restoring = true; deletes[i].pending = true
        let token = deletes[i].token, ident = deletes[i].identifier
        write({ $0.restore(token, identifier: ident) }) { store, ok in
            store.deletes.removeAll { $0.token == token }
            if !ok { store.onError?("Could not undo") }
        }
    }

    /// Runs one save on `writer`'s queue, then `done` here.
    private func write(_ work: @escaping @Sendable (Writer) -> Bool, done: @escaping @MainActor (EventKitStore, Bool) -> Void) {
        inFlight += 1
        writer.queue.async { [writer] in
            let ok = work(writer)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.inFlight -= 1
                    done(self, ok)
                    self.onChange?()
                }
            }
        }
        onChange?()
    }

    /// All events, or this and following: the days and the rule move as the occurrence `one` did. `first`: the series' first event;
    /// nil: the series goes on from `one`.
    private func apply(_ e: CalendarEvent, to ek: EKEvent, series one: EKEvent, first: Date?) throws {
        let old = convert(one), allDay = ek.isAllDay, zone = ek.timeZone ?? TimeZone(identifier: e.timeZoneID) ?? math.timeZone
        let place = one.occurrenceDate.map { allDay ? math.startOfDay($0) : $0 }
        let shift = SeriesShift(old: old, new: e, place: place, math: math)
        let rules = old.recurrence == e.recurrence ? old.recurrence.map { RRule.lines($0, zone: zone) } ?? [] : []
        var e = e
        let r = try shift.moved(first: first, allDay: allDay, zone: zone, rules: rules)
        (e.start, e.end) = (r.start, r.end)
        var new = r.rules == rules ? nil : r.rules.first
        if first == nil, let line = new, RRule.hasCount([line]), let start = one.eventIdentifier.flatMap({ store.event(withIdentifier: $0) }).map({ convert($0).start }) {
            new = RRule.counted([line], minus: shift.count(first: start, allDay: allDay, zone: zone, rule: rules[0])).first
        }
        apply(e, to: ek)
        if let new { ek.recurrenceRules = [Self.rule(line: new)] }
    }

    private func apply(_ e: CalendarEvent, to ek: EKEvent) {
        ek.title = e.title
        ek.location = e.location.isEmpty ? nil : e.location
        ek.notes = e.notes.isEmpty ? nil : e.notes
        ek.isAllDay = e.isAllDay
        ek.startDate = e.start
        ek.endDate = e.isAllDay ? e.end.addingTimeInterval(-1) : e.end
        ek.availability = e.availability == .free ? .free : .busy
        ek.url = e.conferencing.isEmpty ? nil : URL(string: e.conferencing)
        // the rule only when it changed (the Repeat menu saves the series' main event with `.futureEvents`)
        // a rule the fields cannot hold is never written from them
        if ek.recurrenceRules?.first.map(Self.convert) != e.recurrence, e.recurrence?.isHeld != false {
            ek.recurrenceRules = e.recurrence.map { [Self.rule($0)] }
        }
        if e.isAllDay { ek.timeZone = nil }      // all-day events are floating dates
        else if let tz = TimeZone(identifier: e.timeZoneID) { ek.timeZone = tz }
        if let cal = store.calendar(withIdentifier: e.calendarID), cal.allowsContentModifications, ek.calendar?.calendarIdentifier != cal.calendarIdentifier { ek.calendar = cal }
        // Only reminder alarms change, and only when the reminders did (absolute and after-start alarms stay).
        let alarms = ek.alarms ?? []
        if let change = EventKitMapping.alarmChanges(existing: alarms.map(Self.raw), reminders: e.reminders) {
            for i in change.remove { ek.removeAlarm(alarms[i]) }
            for off in change.add { ek.addAlarm(EKAlarm(relativeOffset: off)) }
        }
    }
}

/// The event is no longer in EventKit (deleted or moved somewhere else).
private struct EventGone: LocalizedError { var errorDescription: String? { "This event is no longer in your calendar" } }

/// One delete the grid already shows.
private struct DeleteRecord {
    let token: UUID
    let event: CalendarEvent
    let span: EditSpan
    let identifier: String
    var pending = true, restoring = false
}

/// Reads off the main thread. Everything runs on `queue` only.
private final class Reader: @unchecked Sendable {
    let queue = DispatchQueue(label: "horion.eventkit.reader", qos: .userInitiated)
    private lazy var store = EKEventStore()

    func events(in range: DateInterval, math: CalendarMath) -> [CalendarEvent] {
        store.reset()       // what other stores saved since the last read
        let p = store.predicateForEvents(withStart: range.start, end: range.end, calendars: nil)
        return store.events(matching: p).map { EventKitStore.makeEvent($0, math: math) }
    }
}

/// A second `EKEventStore` on its own serial queue: deletes and their undos save there in order, off the main thread.
/// Everything below runs on `queue` only.
private final class Writer: @unchecked Sendable {
    let queue = DispatchQueue(label: "horion.eventkit.writer", qos: .userInitiated)
    private lazy var store = EKEventStore()
    /// The series as it was before a delete, for its undo.
    private var snapshots: [UUID: SeriesSnapshot] = [:]

    struct Target: Sendable { let identifier: String; let start: Date; let end: Date; let calendarID: String }

    struct SeriesSnapshot {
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
            e.title = title; e.location = location; e.notes = notes; e.url = url
            e.isAllDay = isAllDay; e.startDate = start; e.endDate = end; e.timeZone = timeZone
            e.availability = availability
            e.alarms = alarms.compactMap { $0.copy() as? EKAlarm }
            e.recurrenceRules = rules.compactMap { $0.copy() as? EKRecurrenceRule }
            return e
        }
    }

    private func occurrence(_ t: Target) -> EKEvent? {
        let cals = store.calendar(withIdentifier: t.calendarID).map { [$0] }
        let p = store.predicateForEvents(withStart: t.start.addingTimeInterval(-1), end: max(t.end, t.start).addingTimeInterval(1), calendars: cals)
        return store.events(matching: p).first { $0.eventIdentifier == t.identifier && $0.startDate == t.start }
            ?? store.event(withIdentifier: t.identifier).flatMap { $0.hasRecurrenceRules ? nil : $0 }
    }

    /// Already gone counts as done.
    func delete(_ t: Target, span: EditSpan, token: UUID) -> Bool {
        do {
            switch span {
            case .this:
                guard let ev = occurrence(t) else { return true }
                try store.remove(ev, span: .thisEvent, commit: true)
            case .future, .all:
                guard let first = store.event(withIdentifier: t.identifier) else { return true }
                snapshots[token] = SeriesSnapshot(first)
                if span == .all { try store.remove(first, span: .futureEvents, commit: true) }
                else if let ev = occurrence(t) { try store.remove(ev, span: .futureEvents, commit: true) }
            }
            Log.notice(.store, "eventkit delete ok", .id(t.identifier), .span(span))
            return true
        } catch {
            Log.error(.store, "eventkit delete failed", .id(t.identifier), .span(span), .error(error))
            snapshots[token] = nil
            store.reset()
            return false
        }
    }

    /// The series still there (it was cut short): its old rule again. Gone: made again from the snapshot.
    func restore(_ token: UUID, identifier: String) -> Bool {
        guard let snap = snapshots.removeValue(forKey: token) else { return true }
        do {
            if let first = store.event(withIdentifier: identifier) {
                first.recurrenceRules = snap.rules.compactMap { $0.copy() as? EKRecurrenceRule }
                try store.save(first, span: .futureEvents, commit: true)
            } else if let e = snap.make(in: store) {
                try store.save(e, span: .futureEvents, commit: true)
            } else { Log.error(.store, "eventkit undo delete: no calendar", .id(identifier)); return false }
            Log.notice(.store, "eventkit undo delete ok", .id(identifier))
            return true
        } catch {
            Log.error(.store, "eventkit undo delete failed", .id(identifier), .error(error))
            store.reset()
            return false
        }
    }
}
