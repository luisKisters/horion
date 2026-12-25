import Foundation
import EventKit
import HorionKit

/// Real calendars via EventKit. Google accounts added in System Settings > Internet Accounts (CalDAV), iCloud and
/// "On My Mac" all show up here. This file only copies fields between EventKit and HorionKit values; grouping,
/// colors and status decisions live in `EventKitMapping` (tested).
@MainActor
final class EventKitStore: CalendarStore {
    let store = EKEventStore()
    /// An event store made before the permission keeps giving nothing: it is reset once the permission is there.
    private var hadAccess = false
    private(set) var math: CalendarMath
    private(set) var accounts: [CalendarAccount] = []
    var teammates: [Teammate] { [] }
    var onChange: (() -> Void)?
    let canEditParticipants = false
    var coalescesTextEdits: Bool { true }
    var readsInBackground: Bool { true }
    private var observer: NSObjectProtocol?
    /// A delete that failed in the background (the events are back on the grid).
    var onError: ((String) -> Void)?
    /// A delete of a series that was offered with undo cannot be undone after all.
    var onNoUndo: ((UUID) -> Void)?
    private let writer = Writer(), reader = Reader()
    /// Deletes, newest last: while the delete or its undo is on `writer` (`pending`), its events stay hidden here.
    private var deletes: [DeleteRecord] = []
    /// Changes to "All events" that can be undone.
    var seriesChanges: [(id: UUID, master: String, before: EventKitSeries)] = [], seriesChange: UUID?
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
        if authorization == .authorized { hadAccess = true; reloadCalendars() }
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
        guard authorization == .authorized else { accounts = []; hadAccess = false; return }
        if !hadAccess { hadAccess = true; store.reset() }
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
        guard let (base, start) = EventKitMapping.parts(id, math: math) else { return nil }
        let p = store.predicateForEvents(withStart: start.addingTimeInterval(-1), end: start.addingTimeInterval(2), calendars: nil)
        // its time changed since: an event that does not repeat is still that one
        return store.events(matching: p).first { Self.id($0, math: math) == id } ?? store.event(withIdentifier: base).flatMap { $0.hasRecurrenceRules || $0.isDetached ? nil : $0 }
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

    // MARK: Writing

    @discardableResult
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent {
        let ek = EKEvent(eventStore: store)
        ek.calendar = store.calendar(withIdentifier: event.calendarID) ?? store.defaultCalendarForNewEvents
        apply(event, to: ek, was: nil)
        try Log.check(.store, "eventkit create", .id(event.id)) { try store.save(ek, span: .thisEvent, commit: true) }
        return convert(ek)
    }

    @discardableResult
    func update(_ edited: CalendarEvent, base: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent {
        seriesChange = nil
        guard let ek = ekEvent(edited.id) else { throw EventGone() }
        let event = base.map { edited.rebased(from: $0, onto: convert(ek)) } ?? edited
        if event.calendarID != ek.calendar?.calendarIdentifier, store.calendar(withIdentifier: event.calendarID)?.allowsContentModifications != true { throw NoSuchCalendar() }
        if span == .all, let master = ek.eventIdentifier.flatMap({ store.event(withIdentifier: $0) }) {
            let sure = remember(event, was: convert(ek), master)
            let skip = try apply(event, to: master, series: ek, first: convert(master))
            try Log.check(.store, "eventkit update", .id(event.id), .span(span)) { try store.save(master, span: .futureEvents, commit: true) }
            remove(skip, of: master)
            if let sure { seriesChanges = seriesChanges.suffix(49) + [sure]; seriesChange = sure.id }
            done?(nil)
            return convert(master)
        }
        var skip: [Date] = []
        if span == .future, ek.hasRecurrenceRules { skip = try apply(event, to: ek, series: ek, first: nil) } else { apply(event, to: ek, was: convert(ek)) }
        try Log.check(.store, "eventkit update", .id(event.id), .span(span)) { try store.save(ek, span: span == .this ? .thisEvent : .futureEvents, commit: true) }
        remove(skip, of: ek)
        done?(nil)
        return convert(ek)
    }
    /// Occurrences that the series' new rule adds and the series never had.
    private func remove(_ dates: [Date], of ek: EKEvent) {
        for d in dates {
            let near = store.predicateForEvents(withStart: d, end: math.addDays(d, 1), calendars: ek.calendar.map { [$0] })
            guard let e = store.events(matching: near).first(where: { $0.calendarItemIdentifier == ek.calendarItemIdentifier && $0.startDate == d }) else { continue }
            _ = try? Log.check(.store, "eventkit skip", .id(Self.id(e, math: math))) { try store.remove(e, span: .thisEvent, commit: true) }
        }
    }

    /// The events leave the grid at once; EventKit removes them on `writer`. A failure brings them back with a toast.
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws {
        seriesChange = nil
        guard let ek = ekEvent(event.id) else { throw EventGone() }
        guard let ident = ek.eventIdentifier, let start = ek.startDate, let end = ek.endDate else {
            try Log.check(.store, "eventkit delete", .id(event.id), .span(.this)) { try store.remove(ek, span: .thisEvent, commit: true) }; return
        }
        let token = UUID()
        let master = span == .this ? nil : store.event(withIdentifier: ident)
        // the rest of the question needs a list of the series: `writer` asks it before the delete, and `onNoUndo` takes the offer back
        seriesChange = master.map(Self.canBeRegular) == true ? token : nil
        deletes.append(DeleteRecord(token: token, event: event, span: span, identifier: ident))
        if deletes.count > 100 { deletes.removeFirst(deletes.count - 100) }
        let target = Writer.Target(identifier: ident, start: start, end: end, calendarID: event.calendarID)
        write({ [math] in $0.delete(target, span: span, token: token, math: math) }) { store, result in
            let ok = result != .failed
            if let i = store.deletes.firstIndex(where: { $0.token == token }), !store.deletes[i].restoring {
                if ok { store.deletes[i].pending = false } else { store.deletes.remove(at: i) }
            }
            if result != .done { store.onNoUndo?(token) }
            if !ok { store.onError?("Could not delete \u{201C}\(event.title.isEmpty ? "(No title)" : event.title)\u{201D}") }
        }
    }

    /// After a delete the series gets back its rule ("This and following") or is made again from the old series ("All events").
    func undoSeries(_ change: UUID) -> Bool {
        if let c = seriesChanges.first(where: { $0.id == change }) { return putBack(c) }
        guard let i = deletes.lastIndex(where: { $0.token == change && $0.span != .this }) else { return false }
        // hidden until the series is back: else an undo during the delete would show it, lose it and show it again
        deletes[i].restoring = true; deletes[i].pending = true
        let token = deletes[i].token, ident = deletes[i].identifier
        writer.stops.undo(token)
        write({ $0.restore(token, identifier: ident) }) { store, ok in
            store.deletes.removeAll { $0.token == token }
            if !ok { store.onError?("Could not undo") }
        }
        return true
    }

    func finishWrites() {
        writer.stops.quit()
        let done = DispatchSemaphore(value: 0)
        writer.queue.async { done.signal() }
        if done.wait(timeout: .now() + 5) == .timedOut { Log.error(.store, "eventkit still saving at quit") }
    }

    /// Runs one save on `writer`'s queue, then `done` here.
    private func write<T: Sendable>(_ work: @escaping @Sendable (Writer) -> T, done: @escaping @MainActor (EventKitStore, T) -> Void) {
        inFlight += 1
        writer.queue.async { [writer] in
            let result = work(writer)
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.inFlight -= 1
                    done(self, result)
                    self.onChange?()
                }
            }
        }
        onChange?()
    }

    /// All events, or this and following: the days and the rule move as the occurrence `one` did. `first`: the series' first event;
    /// nil: the series goes on from `one`. Returns what to `remove` once it is saved.
    private func apply(_ e: CalendarEvent, to ek: EKEvent, series one: EKEvent, first: CalendarEvent?) throws -> [Date] {
        let old = convert(one), allDay = ek.isAllDay, zone = ek.timeZone ?? TimeZone(identifier: e.timeZoneID) ?? math.timeZone
        let place = one.occurrenceDate.map { allDay ? math.startOfDay($0) : $0 }
        let shift = SeriesShift(old: old, new: e, place: place, math: math)
        // only what was edited: a day with words of its own does not give them to the others
        var e = e.rebased(from: old, onto: convert(ek))
        // the series' own rule: an occurrence that was moved alone may have none
        let rule = convert(ek).recurrence, same = old.recurrence == e.recurrence
        if same { e.recurrence = rule }
        let rules = same ? rule.map { RRule.lines($0, zone: zone) } ?? [] : []
        let r = try shift.moved(first: first?.start, last: first?.end, allDay: allDay, zone: zone, rules: rules)
        (e.start, e.end) = (r.start, r.end)
        var new = r.rules == rules ? nil : r.rules.first
        if first == nil, let line = new, RRule.hasCount([line]), let start = one.eventIdentifier.flatMap({ store.event(withIdentifier: $0) }).map({ convert($0).start }) {
            new = RRule.counted([line], minus: shift.count(first: start, allDay: allDay, zone: zone, rule: rules[0])).first
        }
        apply(e, to: ek, was: convert(ek))
        if let new { ek.recurrenceRules = [Self.rule(line: new)] }
        return r.skip
    }

    private func apply(_ e: CalendarEvent, to ek: EKEvent, was: CalendarEvent?) {
        Self.apply(e, to: ek, was: was)
        if let cal = store.calendar(withIdentifier: e.calendarID), cal.allowsContentModifications, ek.calendar?.calendarIdentifier != cal.calendarIdentifier { ek.calendar = cal }
    }

    /// Only what differs from `was` (nil: a new event) is set: EventKit holds more than `CalendarEvent` does ("Out of office", an event
    /// without a time zone), and a field that nobody changed must stay as it is.
    static func apply(_ e: CalendarEvent, to ek: EKEvent, was: CalendarEvent?) {
        func changed<T: Equatable>(_ field: KeyPath<CalendarEvent, T>) -> Bool { was?[keyPath: field] != e[keyPath: field] }
        if changed(\.title) { ek.title = e.title }
        if changed(\.location) { ek.location = e.location.isEmpty ? nil : e.location }
        if changed(\.notes) { ek.notes = e.notes.isEmpty ? nil : e.notes }
        if changed(\.isAllDay) || changed(\.start) || changed(\.end) {
            ek.isAllDay = e.isAllDay
            ek.startDate = e.start
            ek.endDate = e.isAllDay ? e.end.addingTimeInterval(-1) : e.end
        }
        if changed(\.availability) { ek.availability = e.availability == .free ? .free : .busy }
        if changed(\.conferencing) { ek.url = e.conferencing.isEmpty ? nil : URL(string: e.conferencing) }
        // (the Repeat menu saves the series' main event with `.futureEvents`) a rule the fields cannot hold is never written from them
        if ek.recurrenceRules?.first.map(Self.convert) != e.recurrence, e.recurrence?.isHeld != false {
            ek.recurrenceRules = e.recurrence.map { [Self.rule($0)] }
        }
        if changed(\.isAllDay) || changed(\.timeZoneID) {
            if e.isAllDay { ek.timeZone = nil }      // all-day events are floating dates
            else if let tz = TimeZone(identifier: e.timeZoneID) { ek.timeZone = tz }
        }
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

private struct NoSuchCalendar: LocalizedError { var errorDescription: String? { "The event cannot move to that calendar" } }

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
    let stops = DeleteStops()
    private lazy var store = EKEventStore()
    /// The series as it was before a delete, for its undo. Nil: undo is not sure.
    private var snapshots: [UUID: EventKitSeries?] = [:]

    struct Target: Sendable { let identifier: String; let start: Date; let end: Date; let calendarID: String }

    private func occurrence(_ t: Target) -> EKEvent? {
        let cals = store.calendar(withIdentifier: t.calendarID).map { [$0] }
        let p = store.predicateForEvents(withStart: t.start.addingTimeInterval(-1), end: max(t.end, t.start).addingTimeInterval(1), calendars: cals)
        return store.events(matching: p).first { $0.eventIdentifier == t.identifier && $0.startDate == t.start }
            ?? store.event(withIdentifier: t.identifier).flatMap { $0.hasRecurrenceRules ? nil : $0 }
    }

    /// `forGood`: the series could not be put back as it was.
    enum Deleted { case failed, done, forGood }

    /// Already gone counts as done.
    func delete(_ t: Target, span: EditSpan, token: UUID, math: CalendarMath) -> Deleted {
        var sure = true
        do {
            switch span {
            case .this:
                guard let ev = occurrence(t) else { return .done }
                try store.remove(ev, span: .thisEvent, commit: true)
            case .future, .all:
                sure = EventKitStore.isRegular(t.identifier, in: EKEventStore(), math: math) { [stops] in stops.skipsCheck(token) }
                if stops.isUndone(token) { return .done }       // undo came first: the series stays
                snapshots[token] = .some(nil)
                guard let first = store.event(withIdentifier: t.identifier) else { return .forGood }
                _ = first.refresh()     // what the app's other stores saved just before
                if sure { snapshots[token] = EventKitSeries(first) }
                if span == .all { try store.remove(first, span: .futureEvents, commit: true) }
                else if let ev = occurrence(t) { try store.remove(ev, span: .futureEvents, commit: true) }
                else { snapshots[token] = .some(nil); return .forGood }
            }
            Log.notice(.store, "eventkit delete ok", .id(t.identifier), .span(span))
            return sure ? .done : .forGood
        } catch {
            Log.error(.store, "eventkit delete failed", .id(t.identifier), .span(span), .error(error))
            snapshots.removeValue(forKey: token)
            store.reset()
            return .failed
        }
    }

    /// The series still there (it was cut short): its old rule again. Gone: made again from the snapshot.
    func restore(_ token: UUID, identifier: String) -> Bool {
        guard let kept = snapshots.removeValue(forKey: token) else { return true }     // the delete failed or never began
        guard let snap = kept else { return false }     // undo was faster than the answer that it is not sure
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
