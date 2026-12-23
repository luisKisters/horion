import Foundation
import HorionKit

/// Repeating events: their rules, which Google keeps on the series' main event only, the undo of a deleted series, and the calls that
/// cut a series in two.
extension GoogleStore {
    /// What a delete took away: one event or a series. `taken`: Google answered it. `rule`: the lines "This and following" replaced.
    struct DeletedSeries { let cal: String, master: String, items: [GEvent]; var events: [CalendarEvent], rule: [String]? = nil, taken = false, undone = false }

    /// Where the rule put an occurrence: it may have been moved alone since.
    func place(_ ref: (cal: String, gid: String)) -> Date? {
        syncs[ref.cal]?.items[ref.gid]?.originalStartTime.flatMap { GoogleMapping.date($0, zone: zone) }
    }
    /// Where a series is cut for this and following: at the occurrence's place, as the count and UNTIL go by places, not by moved starts.
    func cutoff(_ e: CalendarEvent, _ ref: (cal: String, gid: String)) -> (Date, zone: TimeZone) {
        let own = calendars.first { $0.id == ref.cal }?.timeZone.flatMap(TimeZone.init(identifier:)) ?? zone
        var placed = e
        placed.start = place(ref) ?? e.start
        return (GoogleMapping.cutoff(placed, appZone: zone, calendarZone: own), own)
    }

    /// Where an event is at Google when it is no longer in the list: an older one whose piece was let go is known by its own id. A
    /// series created here: once a sync brought its occurrences, the id the app knows it by has no Google event of its own.
    func insertedSeries(_ id: String) -> (cal: String, gid: String)? {
        let own = "google:\(email)/"
        guard let key = aliases.first(where: { $0.value == id })?.key ?? (id.hasPrefix(own) ? String(id.dropFirst(own.count)) : nil), let slash = key.lastIndex(of: "/") else { return nil }
        return (String(key[..<slash]), String(key[key.index(after: slash)...]))
    }

    /// Google keeps a deleted event as "cancelled": the event or the series is confirmed again, or gets its old rule back. Nobody is emailed.
    func restoreDeletedSeries(_ event: CalendarEvent) {
        if queue.cancelDelete(event.id) { rebuild(); onChange?(); return }       // it had not gone to Google
        guard let d = deletedSeries[event.id] else { return }
        guard d.taken else {
            // the delete's own answer starts the undo; it shows at once
            deletedSeries[event.id]?.undone = true
            for e in d.events { queue.show(e) }
            rebuild(); onChange?()
            return
        }
        deletedSeries[event.id] = nil
        for g in d.items { upsert(d.cal, g) }
        let api = api, back = GEvent(status: "confirmed", recurrence: d.rule)
        run({ try await api.patch(calendarID: d.cal, eventID: d.master, back, notify: false, conference: false) }, on: d.items.first?.recurringEventId ?? d.master,
            shows: Dictionary(d.events.map { ($0.id, list[$0.id] ?? $0) }, uniquingKeysWith: { a, _ in a }),
            report: { [weak self] why in if let why { self?.onError?("\u{201C}\(event.title.isEmpty ? "(No title)" : event.title)\u{201D} is still deleted: \(why)") } },
            done: { [weak self] g in
                if d.items.count == 1, d.items[0].id == g.id { self?.upsert(d.cal, g) }     // one event: as Google has it now
                self?.scheduleResync()
            },
            failed: { [weak self] in for g in d.items { if let id = g.id { self?.removeG(d.cal, id) } } })
        rebuild()
        onChange?()
    }

    /// The Repeat row of an instance: its rule is on the series' main event, read once.
    func loadRecurrence(_ event: CalendarEvent) {
        guard event.recurrence == nil, let ref = list.refs[event.id], let master = syncs[ref.cal]?.items[ref.gid]?.recurringEventId else { return }
        let key = "\(ref.cal)/\(master)"
        guard seriesRules[key] == nil else { return }
        seriesRules[key] = .some(nil)       // asked: not again while the answer is on the way
        readRule(key)
    }

    /// Reads a series' rule from its main event. A local rule change or a later read made while the read is on the way wins. A
    /// failed read is asked again next time. `key`: "<calendar>/<main event id>".
    func readRule(_ key: String) {
        let ids = key.split(separator: "/", maxSplits: 1).map(String.init)
        ruleVersions[key, default: 0] += 1
        let api = api, version = ruleVersions[key]
        run({ try await api.get(calendarID: ids[0], eventID: ids[1]) }, done: { [weak self] g in
            guard let self, self.ruleVersions[key] == version else { return }
            let rule = RRule.recurrence(g.recurrence ?? [])
            guard self.seriesRules[key] != .some(rule) else { return }
            self.seriesRules[key] = .some(rule)
            self.rebuild(); self.onChange?()
        }, failed: { [weak self] in
            // a first read is asked again next time; a rule read before stays
            if let self, self.ruleVersions[key] == version, self.seriesRules[key] == .some(nil) { self.seriesRules[key] = nil }
        })
    }
}

extension GoogleCalendarAPI {
    /// This and following: a new series from the moved occurrence with the change, then the old one ends the second before `cut`. Returns the new one.
    func split(_ cal: String, series master: String, at cut: Date, change: GEvent, shift: SeriesShift, defaults: [GReminder], zone: TimeZone, notify: Bool) async throws -> GEvent {
        let m = try await get(calendarID: cal, eventID: master)
        let lines = m.recurrence ?? []
        var past = 0
        if change.recurrence == nil && RRule.hasCount(lines) {
            // dates without a zone are in the series' zone
            let rz = TimeZone(identifier: m.start?.timeZone ?? "") ?? zone
            past = RRule.positions(instances: try await instanceCount(calendarID: cal, eventID: master, before: cut, zone: rz), lines: lines, before: cut, zone: rz)
        }
        let ownRule = change.recurrence
        var change = GoogleMapping.keeping(GoogleMapping.keptReminders(m.reminders, defaults: defaults), in: change), first = shift.new
        if let r = try GoogleMapping.moved(m, by: shift, following: true, newRule: change.recurrence != nil) {
            first = r.event
            if let lines = r.lines { change.recurrence = RRule.counted(lines, minus: past) }
        }
        let (start, end) = GoogleMapping.times(first, zone: shift.math.timeZone)
        var made = GoogleMapping.following(m, change: change, start: start, end: end, past: past)
        // sent again after a lost answer it is the same new series, not one more
        made.id = GoogleMapping.newID("\(master)/\(RRule.stamp(cut))")
        // an earlier try ended the old series already: its rule has an end now that the new series must not get
        if ownRule == nil, lines.contains(where: { RRule.parse($0)?.until.map { $0 < cut } ?? false }) {
            made.recurrence = try await get(calendarID: cal, eventID: made.id!).recurrence
        }
        let g = try await insertOnce(calendarID: cal, made, notify: notify, conference: made.conferenceData != nil)
        do {
            try await endSeries(cal, series: master, rule: lines, before: cut, notify: false)
        } catch {
            // the answer may be lost although the old series ended: read it again, and delete the new series only when
            // the old one surely did not end (so a second Send does not make a third series)
            guard let now = try? await get(calendarID: cal, eventID: master) else { throw error }
            guard now.recurrence == m.recurrence else { return g }
            if let id = g.id {
                do { try await delete(calendarID: cal, eventID: id, notify: notify) } catch { Log.error(.google, "google undo of new series failed", .id(id), .error(error)) }
            }
            throw error
        }
        return g
    }

    /// The series ends the second before `cut`.
    func endSeries(_ cal: String, series master: String, rule: [String], before cut: Date, notify: Bool) async throws {
        _ = try await patch(calendarID: cal, eventID: master, GEvent(recurrence: RRule.ended(rule, until: cut.addingTimeInterval(-1))), notify: notify, conference: false)
    }
}
