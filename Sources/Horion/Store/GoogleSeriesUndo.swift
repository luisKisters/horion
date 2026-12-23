import Foundation
import HorionKit

/// Undo of a delete, and of a change to "All events" or "This and following". Google keeps a series as its main event and the days that
/// were changed or taken out alone. Both are read before the change, and undo puts exactly them back: the same series, no copy, no email.
extension GoogleStore {
    final class SeriesChange {
        let id: UUID, cal: String, master: String
        /// Set: this one event was deleted, not a series.
        let single: String?
        /// What was here before.
        let items: [GEvent]
        var events: [CalendarEvent]
        let before = SeriesBefore()
        init(_ id: UUID, _ cal: String, _ master: String, single: String?, items: [GEvent], events: [CalendarEvent]) {
            self.id = id; self.cal = cal; self.master = master; self.single = single; self.items = items; self.events = events
        }
    }

    /// The occurrences of a series that are here.
    func occurrences(_ master: String, _ cal: String) -> [CalendarEvent] {
        let sid = eventID(cal, master)
        return list.all.filter { $0.seriesID == sid || $0.id == sid }
    }

    /// `events`: what the change is about to alter or take away.
    func remember(_ cal: String, _ master: String, single: String? = nil, _ events: [CalendarEvent], id: UUID = UUID()) -> SeriesChange {
        let c = SeriesChange(id, cal, master, single: single, items: events.compactMap { list.refs[$0.id].flatMap { syncs[cal]?.items[$0.gid] } }, events: events)
        seriesChanges = seriesChanges.suffix(49) + [c]
        if single == nil { seriesChange = c.id }
        return c
    }

    /// "All events" or "This and following": `work` writes the change. `was`: the occurrence it was made on, before it.
    func changeSeries(_ cal: String, _ master: String, was: CalendarEvent, shows: [String: CalendarEvent?], settles: String? = nil, report: Report?, done: @escaping @MainActor () -> Void,
                      failed: @escaping @MainActor () -> Void, _ work: @escaping @Sendable (SeriesBefore) async throws -> Void) {
        let api = api, before = remember(cal, master, occurrences(master, cal).map { $0.id == was.id ? was : $0 }).before
        run({
            await api.keep(before, cal, master)
            try await before.write { try await work(before) }
        }, on: master, shows: shows, settles: settles, report: report, done: { [weak self] in done(); self?.scheduleResync() }, failed: failed)
    }

    func undoSeries(_ id: UUID) -> Bool {
        if let e = waitingDeletes.first(where: { $0.value == id })?.key {      // it had not gone to Google
            waitingDeletes[e] = nil
            guard queue.cancelDelete(e) else { return false }
            rebuild(); onChange?()
            return true
        }
        guard let c = seriesChanges.first(where: { $0.id == id }) else { return false }
        putBack(c)
        return true
    }

    /// Goes to Google after the change itself, like every write to the series. It shows at once.
    func putBack(_ c: SeriesChange) {
        seriesChanges.removeAll { $0 === c }
        let api = api, cal = c.cal, master = c.master, single = c.single != nil, before = c.before, name = c.events.first?.title ?? ""
        var shows: [String: CalendarEvent?] = [:]
        if !single { for m in [master, before.made].compactMap({ $0 }) { for e in occurrences(m, cal) { shows[e.id] = .some(nil) } } }
        for e in c.events { shows[e.id] = e }
        run({ () -> GEvent? in
            guard before.taken else { return nil }       // Google did not take the change: nothing to undo
            return single ? try await api.patch(calendarID: cal, eventID: master, GEvent(status: "confirmed"), notify: false, conference: false)
                : try await api.putBack(before, cal, master)
        }, on: c.items.first?.recurringEventId ?? master, shows: shows, report: { [weak self] why in
            if let why { self?.onError?("\u{201C}\(name.isEmpty ? "(No title)" : name)\u{201D} did not come back: \(why)") }
        }, done: { [weak self] g in
            guard let self, let g else { return }
            let ids = [master, before.made].compactMap { $0 }
            // days that were changed or taken out alone since stay as they are
            let own = before.since
            if !single { for (gid, now) in self.syncs[cal]?.items ?? [:] where !own.contains(gid) && (ids.contains(gid) || now.recurringEventId.map(ids.contains) == true) { self.removeG(cal, gid) } }
            for old in c.items where !own.contains(old.id ?? "") { self.upsert(cal, old) }
            if single { self.upsert(cal, g) }      // as Google has it now
            if self.seriesRules["\(cal)/\(master)"] != nil { self.readRule("\(cal)/\(master)") }
            self.scheduleResync()
        }, failed: { [weak self] in self?.scheduleResync() })
        rebuild()
        onChange?()
    }
}

/// How a series was before a change: its main event and the days changed or taken out alone. Filled in while the change is written.
final class SeriesBefore: @unchecked Sendable {
    private let lock = NSLock()
    private var _events: [GEvent] = [], _made: String?
    var events: [GEvent] { get { lock.withLock { _events } } set { lock.withLock { _events = newValue } } }
    private var _taken = false, _deleted = false, _since: Set<String> = []
    /// Days that were changed or taken out alone after the change.
    var since: Set<String> { get { lock.withLock { _since } } set { lock.withLock { _since = newValue } } }
    /// Google took the change.
    var taken: Bool { get { lock.withLock { _taken } } set { lock.withLock { _taken = newValue } } }
    /// A lost answer counts as taken: undo looks at what is there and sends only what differs.
    func write(_ work: @Sendable () async throws -> Void) async throws {
        do { try await work(); taken = true } catch { if error is URLError { taken = true }; throw error }
    }
    /// The change was a delete of the whole series.
    var deleted: Bool { get { lock.withLock { _deleted } } set { lock.withLock { _deleted = newValue } } }
    /// The second series that "This and following" made.
    var made: String? { get { lock.withLock { _made } } set { lock.withLock { _made = newValue } } }
}

private struct NotKept: LocalizedError { var errorDescription: String? { "Google did not say how it was before" } }

extension GoogleCalendarAPI {
    /// A failure stops only the undo, not the change.
    func keep(_ before: SeriesBefore, _ cal: String, _ master: String) async { before.events = (try? await series(cal, master)) ?? [] }

    private func series(_ cal: String, _ master: String) async throws -> [GEvent] {
        let m = try await get(calendarID: cal, eventID: master)
        guard let uid = m.iCalUID else { throw NotKept() }
        return [m] + (try await days(cal, uid: uid)).filter { $0.recurringEventId == master }
    }

    func putBack(_ before: SeriesBefore, _ cal: String, _ master: String) async throws -> GEvent {
        let confirmed = GEvent(status: before.events.first?.status ?? "confirmed")
        // a deleted series is all there again once it is confirmed; the rest is for what the change itself reset
        var now = before.deleted ? try await patch(calendarID: cal, eventID: master, confirmed, notify: false, conference: false) : nil
        guard let old = before.events.first, let uid = old.iCalUID else { if let now { return now }; throw NotKept() }
        if now == nil { now = try await get(calendarID: cal, eventID: master) }
        if let p = GoogleMapping.back(to: old, from: now!) { now = try await patch(calendarID: cal, eventID: master, p, notify: false, conference: p.conferenceData != nil) }
        // the days on their own: the change may have reset them
        let there = Dictionary(try await days(cal, uid: uid).map { ($0.id ?? "", $0) }, uniquingKeysWith: { a, _ in a })
        before.since = Set(there.keys).subtracting(before.events.compactMap(\.id))
        for day in before.events.dropFirst() {
            guard let id = day.id else { continue }
            if day.status == "cancelled" {
                if there[id]?.status != "cancelled" { try await delete(calendarID: cal, eventID: id, notify: false) }
                continue
            }
            var day = day, here = there[id]
            if here == nil { here = try await get(calendarID: cal, eventID: id) }
            if here?.status == "cancelled" { here = try await patch(calendarID: cal, eventID: id, GEvent(status: day.status), notify: false, conference: false) }
            day.status = here?.status
            if let p = GoogleMapping.back(to: day, from: here!) { _ = try await patch(calendarID: cal, eventID: id, p, notify: false, conference: p.conferenceData != nil) }
        }
        // last: when something before failed, these days are still there
        if let made = before.made { try await delete(calendarID: cal, eventID: made, notify: false) }
        return now!
    }
}
