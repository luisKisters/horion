import Foundation
import HorionKit

/// One Google account through the Google Calendar API (v4 Phase 8b). Unlike EventKit it writes my reply (a PATCH of my own attendee
/// entry), the guest list, new Meet links (`conferenceDataVersion=1`), and lets the editor choose whether guests hear about a change
/// (`sendUpdates=all|none`: "Send update" / "Save without sending", "Delete event" / "without email").
///
/// The `CalendarStore` calls are synchronous, so writes apply to the local copy at once and go to Google in the background; the
/// server's answer then replaces the local copy. Network work runs off the main thread and comes back through `deliver`
/// (a run-loop perform: headless runs pump the run loop from inside a main-queue block, where a main-actor Task would never run).
/// The calendars and every calendar's sync state are cached on disk (Application Support), so a launch shows the last known events
/// before the first sync.
@MainActor
final class GoogleStore: CalendarStore {
    let email: String
    let api: GoogleCalendarAPI
    private(set) var zone: TimeZone
    private let file: GoogleCacheFile?
    /// Hands a finished background result to the main actor. Called off the main thread; set once (tests use a main-actor Task).
    nonisolated(unsafe) var deliver: @Sendable (@escaping @MainActor () -> Void) -> Void = GoogleStore.runLoopDeliver
    var onChange: (() -> Void)?
    /// A write failed: the local copy is restored and the model says so.
    var onError: ((String) -> Void)?
    /// A request failed, also one whose `report` says why in place of `onError` (a held send): quit stays open for it.
    var onRefused: (() -> Void)?
    /// Google refused a new event: the model opens it again as a draft (`restoreDraft`), with what was typed. Also gets the
    /// temporary id the app knew the event by.
    var onInsertFailed: ((CalendarEvent, String) -> Void)?
    /// Every finished request, as "PATCH /calendars/…/events/…?sendUpdates=all" (newest last).
    private(set) var requestLog: [String] = []
    var onRequest: ((String) -> Void)?

    private(set) var calendars: [GCalendarListEntry] = []
    private(set) var syncs: [String: GoogleCalendarSync] = [:]
    /// Every event of the account, mapped.
    private(set) var list = GoogleEvents()
    private(set) var inFlight = 0
    private(set) var isSyncing = false
    /// A round is wanted for something the running one may have missed: it starts when that one ends.
    private var syncAgain = false
    private var syncStarted = ContinuousClock.now
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    /// The last round's errors per Google calendar id (the other calendars still synced).
    private(set) var calendarErrors: [String: String] = [:]
    /// Google refused the refresh token (revoked, expired, password change): the account must sign in again.
    private(set) var needsReconnect = false
    /// The account was removed: answers still on the way change nothing and write no cache.
    var isClosed = false
    /// Our id of an event created here, by "calendar/google id": the id the editor already holds stays the event's id.
    private(set) var aliases: [String: String] = [:]
    /// Inserts that have not come back yet (our temporary ids), and what was done to them meanwhile.
    private var pendingInserts: Set<String> = []
    private struct Waiting { var edit: (event: CalendarEvent, notify: Bool, report: Report?)?; var deleteNotify: Bool? }
    private var waiting: [String: Waiting] = [:]
    /// Gets nil once Google took a write, or the reason why not (`send`).
    typealias Report = @MainActor (String?) -> Void
    /// Our writes still on the way, by event id (nil: deleted here). Every rebuild lays them over the server's copy, so a change
    /// does not jump back before its own answer arrives. `token` says which write set the entry.
    private var openWrites: [String: (token: Int, event: CalendarEvent?)] = [:]
    private var lastToken = 0
    /// The newest write per event or series that is on the way: the next one waits for it.
    private var writes: [String: (token: Int, task: Task<Void, Never>)] = [:]
    /// Our writes that landed while a sync round ran: the round read the server before them, so they are applied again on top.
    private var writesDuringSync: [(cal: String, gid: String, event: GEvent?)] = []
    /// The rules of series whose main event was read (`loadRecurrence`), by "<calendar>/<main event id>": instances do not carry it.
    var seriesRules: [String: Recurrence?] = [:]
    /// Series deleted here, for undo: by the occurrence the delete was asked for.
    var deletedSeries: [String: DeletedSeries] = [:]
    /// Counts the local rule changes and the reads of the main event per series: only the newest of them sets the rule.
    var ruleVersions: [String: Int] = [:]
    /// The full-sync window around "now".
    var window: () -> DateInterval = { DateInterval(start: Date().addingTimeInterval(-400 * 86400), end: Date().addingTimeInterval(800 * 86400)) }

    init(email: String, api: GoogleCalendarAPI, zone: TimeZone = .current, cacheURL: URL? = nil) {
        self.email = email; self.api = api; self.zone = zone; file = cacheURL.map(GoogleCacheFile.init)
        guard let c = file?.load() else { return }
        calendars = c.calendars; syncs = c.syncs
        rebuild()
    }

    // MARK: CalendarStore

    func requestAccess() async {}
    func refresh() { sync() }      // ⌘R, focus and the 60 s poll
    /// Also what waits for Google's answer: an all-day event with the old zone's midnight would go to Google as another day.
    func timeZoneChanged(to new: TimeZone) {
        let old = CalendarMath(timeZone: zone), m = CalendarMath(timeZone: new); zone = new; list = GoogleEvents()      // nothing mapped before counts
        openWrites = openWrites.mapValues { ($0.token, $0.event.map { m.keepingDay($0, from: old) }) }
        for (id, w) in waiting { if let e = w.edit { waiting[id]?.edit?.event = m.keepingDay(e.event, from: old) } }
        for (id, d) in deletedSeries { deletedSeries[id]?.events = d.events.map { m.keepingDay($0, from: old) } }
        rebuild()
    }

    func events(in range: DateInterval) -> [CalendarEvent] { list.events(in: range) }
    /// Whether an event with this iCalUID is in a calendar outside `hidden` (the composite store hides EventKit's CalDAV copy of it).
    func has(externalID uid: String, hiding hidden: Set<String>) -> Bool { list.uids.contains { $0.value.contains(uid) && !hidden.contains($0.key) } }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { list.all.occurrence(of: event, after: after) }

    // MARK: Sync

    /// One sync round for every calendar: the calendar list, then each calendar's changes since its sync token (410: in full again).
    /// A calendar that fails keeps what it had; the others still sync.
    func sync() {
        guard !isSyncing, !isClosed else { return }
        isSyncing = true
        syncStarted = .now
        Log.notice(.sync, "google round start", .id(accountID))
        writesDuringSync = []
        inFlight += 1
        let api = api, start = syncs, window = window()
        Task.detached {
            let result: Result<SyncResult, Error>
            do {
                result = .success(try await Self.fetch(api, since: start, window: window) { list, done in Self.runLoopDeliverOrCustom(self) { $0.arrived(list, done) } })
            } catch { result = .failure(error) }
            self.deliverResult(result)
        }
    }

    /// Before the round is over: the list, or a calendar's first sync.
    private func arrived(_ list: [GCalendarListEntry], _ done: (id: String, sync: GoogleCalendarSync)?) {
        guard isSyncing, !isClosed, done != nil || list != calendars else { return }
        calendars = list
        if let done { syncs[done.id] = withOurWrites(done.sync, done.id) }
        rebuild()
        if done != nil { saveCache() }
        onChange?()
    }

    private func withOurWrites(_ sync: GoogleCalendarSync, _ cal: String) -> GoogleCalendarSync { sync.applying(writesDuringSync.filter { $0.cal == cal }.map { ($0.gid, $0.event) }) }

    /// The calendar's events are here (also from the cache). Before its first sync another copy of it shows, if there is one.
    func hasSynced(_ gcal: String) -> Bool { syncs[gcal]?.syncToken != nil }
    /// Every calendar's events were here once, except those that Google refuses to give. A calendar added later changes nothing.
    private(set) var isComplete = false
    private func checkComplete(refused: Set<String> = []) {
        if !isComplete { isComplete = !calendars.isEmpty && calendars.allSatisfy { $0.isBusyOnly || hasSynced($0.id) || refused.contains($0.id) } }
    }

    nonisolated private func deliverResult(_ r: Result<SyncResult, Error>) {
        Self.runLoopDeliverOrCustom(self) { s in
            s.isSyncing = false
            s.inFlight -= 1
            guard !s.isClosed else { return }
            switch r {
            case .success(let res):
                Log.notice(.sync, "google round done", .id(s.accountID), .n("calendars", res.calendars.count), .n("failed", res.errors.count), .ms(since: s.syncStarted))
                // per calendar into the live state: a calendar that failed keeps its own
                var next: [String: GoogleCalendarSync] = [:]
                for c in res.calendars { if let v = res.syncs[c.id] ?? s.syncs[c.id] { next[c.id] = s.withOurWrites(v, c.id) } }
                s.writesDuringSync = []
                var changedSeries: Set<String> = []
                for (cal, sync) in next {
                    let old = s.syncs[cal]?.items ?? [:]
                    for (gid, g) in sync.items where old[gid] != g { if let m = g.recurringEventId { changedSeries.insert("\(cal)/\(m)") } }
                }
                let news = res.calendars != s.calendars || next.mapValues(\.items) != s.syncs.mapValues(\.items), status = (s.lastSync == nil, s.lastError, s.needsReconnect)
                let full = next.mapValues(\.fullAt) != s.syncs.mapValues(\.fullAt)
                s.calendars = res.calendars
                s.syncs = next
                s.checkComplete(refused: res.refused)
                // a series whose occurrences changed may have a new rule (changed elsewhere): its main event is read again
                for key in changedSeries where s.seriesRules[key] != nil { s.readRule(key) }
                s.calendarErrors = res.errors
                s.lastSync = Date(); s.needsReconnect = false
                s.lastError = res.errors.isEmpty ? nil : res.offline ? Self.syncReason(URLError(.notConnectedToInternet)) : "\(res.errors.count) calendar\(res.errors.count == 1 ? "" : "s") did not sync"
                // most rounds bring nothing: then nothing is mapped, written or drawn again
                if news { s.rebuild() }
                if news || full { s.saveCache() }
                if news || status != (false, s.lastError, false) { s.onChange?() }
            case .failure(let e):
                Log.error(.sync, "google round failed", .id(s.accountID), .error(e), .ms(since: s.syncStarted))
                s.writesDuringSync = []
                if case GoogleCalendarAPI.APIError.needsReconnect = e { s.needsReconnect = true }
                s.lastError = Self.syncReason(e)
                s.onChange?()
            }
            if s.syncAgain { s.syncAgain = false; s.sync() }
        }
    }

    /// The events from every calendar's sync state, with our open writes over them.
    func rebuild() {
        list.build(calendars.compactMap { c in syncs[c.id].map { (c, $0) } }, zone: zone, key: calendarKey, id: { aliases["\($0)/\($1)"] ?? eventID($0, $1) },
                   rules: seriesRules, over: openWrites.mapValues(\.event))
        checkComplete()
    }

    // MARK: Writes

    /// Runs one request in the background; `done` gets the answer on the main actor. After a failure the event is as Google has it.
    /// `key`: the event or its series at Google: writes to it go one after the other, or an older one could arrive last. `shows`: the local copies of this write, kept over rebuilds until its answer. `report`: told how it went, instead of `onError`.
    func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T, on key: String? = nil, shows: [String: CalendarEvent?] = [:], report: Report? = nil,
                                  done: @escaping @MainActor (T) -> Void, failed: @escaping @MainActor () -> Void) {
        inFlight += 1
        lastToken += 1
        let token = lastToken
        for (id, e) in shows { openWrites[id] = (token, e) }
        let log = api.log
        let before = log.count
        let started = ContinuousClock.now, first = shows.keys.first ?? ""   // one of the events of a series write
        let last = key.flatMap { writes[$0]?.task }
        let task = Task.detached {
            await last?.value
            let r: Result<T, Error>
            do { r = .success(try await work()) } catch { r = .failure(error) }
            Self.runLoopDeliverOrCustom(self) { s in
                s.inFlight -= 1
                if let key, s.writes[key]?.token == token { s.writes[key] = nil }
                for id in shows.keys where s.openWrites[id]?.token == token { s.openWrites[id] = nil }
                for line in log.lines.dropFirst(before) { s.logRequest(line) }
                guard !s.isClosed else {
                    report?("\(s.email) was removed")
                    for w in s.waiting.values { w.edit?.report?("\(s.email) was removed") }
                    s.waiting = [:]
                    return
                }
                var why: String?
                switch r {
                case .success(let v):
                    Log.notice(.google, shows.isEmpty ? "google read ok" : "google write ok", .id(first), .n("events", shows.count), .ms(since: started))
                    done(v)
                case .failure(let e):
                    Log.error(.google, shows.isEmpty ? "google read failed" : "google write failed", .id(first), .n("events", shows.count), .error(e), .ms(since: started))
                    s.lastError = Self.reason(e); if case GoogleCalendarAPI.APIError.needsReconnect = e { s.needsReconnect = true }
                    failed()
                    // a failed read (a series' rule) is not a refused write: no toast, and quit does not stay open for it
                    if !shows.isEmpty { s.onRefused?() }
                    why = s.needsReconnect ? "Google signed \(s.email) out. Connect it again in Settings." : Self.reason(e)
                    if report == nil && !shows.isEmpty { s.onError?(why!) }
                }
                // a read (a series' rule) says itself when it brought news
                if !shows.isEmpty { s.rebuild(); s.saveCache() }
                if !shows.isEmpty || why != nil { s.onChange?() }
                report?(why)
            }
        }
        if let key { writes[key] = (token, task) }
    }

    /// Our own write into the sync state (and into the list a running round re-applies).
    func upsert(_ cal: String, _ g: GEvent) {
        syncs[cal, default: GoogleCalendarSync()].upsert(g)
        if isSyncing, let id = g.id { writesDuringSync.append((cal, id, g)) }
    }
    func removeG(_ cal: String, _ gid: String) {
        syncs[cal]?.remove(gid)
        if isSyncing { writesDuringSync.append((cal, gid, nil)) }
    }

    private func logRequest(_ line: String) {
        requestLog = requestLog.suffix(49) + [line]
        onRequest?(line)
    }

    private func local(_ e: CalendarEvent) {
        list.put(e)
        onChange?()
    }
    private func dropLocal(_ ids: Set<String>) {
        list.remove(ids)
        onChange?()
    }

    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent {
        guard let cal = googleCalendar(event.calendarID) else { throw NotGoogle() }
        if event.reminders.count > GoogleMapping.maxReminders { throw TooManyReminders() }
        let meet = event.conferencing == GoogleMapping.newMeetLink
        var body = GoogleMapping.body(event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil, defaults: calendars.first { $0.id == cal }?.defaultReminders)
        // The id is made here: when Google's answer is lost, the same draft saved again is the same event at Google.
        let gid = GoogleMapping.newID(event.id)
        body.id = gid
        var temp = event
        temp.id = eventID(cal, gid)
        let tempID = temp.id, made = body
        pendingInserts.insert(tempID)
        Log.notice(.store, "google create", .id(tempID), .flag("notify", notify))
        local(temp)
        let api = api
        run({ try await api.insertOnce(calendarID: cal, made, notify: notify, conference: meet) }, on: gid, shows: [tempID: temp],
            done: { [weak self] g in
                guard let self else { return }
                self.pendingInserts.remove(tempID)
                if let gid = g.id { self.aliases["\(cal)/\(gid)"] = tempID }
                self.upsert(cal, g)
                self.rebuild()
                if made.recurrence != nil { self.scheduleResync() }      // the occurrences
                // what happened to it while the insert was on the way
                if let w = self.waiting.removeValue(forKey: tempID), let now = self.list[tempID] {
                    do {
                        if let n = w.deleteNotify { try self.delete(now, span: .this, notify: n) }
                        else if let edit = w.edit { var e = edit.event; e.id = tempID; if e.conferencing == GoogleMapping.newMeetLink { e.conferencing = now.conferencing }; _ = try self.update(e, base: nil, span: .this, notify: edit.notify, done: edit.report) }
                    } catch {
                        // a held send waits for this answer (else it stays "sending")
                        Log.error(.store, "google held write failed", .id(tempID), .error(error)); w.edit?.report?((error as? LocalizedError)?.errorDescription ?? Self.reason(error))
                    }
                }
            },
            failed: { [weak self] in
                // what was typed, with edits made while the insert was on the way; nothing when it was deleted meanwhile (also undo)
                var back = self?.waiting[tempID]?.edit?.event ?? self?.list[tempID] ?? event; back.id = event.id   // a sync round drops it from the list
                let deleted = self?.waiting[tempID]?.deleteNotify != nil
                self?.pendingInserts.remove(tempID)
                self?.waiting.removeValue(forKey: tempID)?.edit?.report?("Google did not take the new event")
                self?.dropLocal([tempID])
                if !deleted { self?.onInsertFailed?(back, tempID) }
            })
        return temp
    }

    /// A changed guest list is Google's list now with my own adds, removals and changes, so guests that others added stay and every
    /// guest keeps the reply Google has.
    func update(_ event: CalendarEvent, base: CalendarEvent?, span: EditSpan, notify: Bool, done report: Report?) throws -> CalendarEvent {
        var event = event
        if let base, let now = list[event.id], let guests = GoogleMapping.mergedGuests(base: base, edited: event, now: now) { event.attendees = guests }
        Log.notice(.store, "google update", .id(event.id), .span(span), .flag("notify", notify))
        if pendingInserts.contains(event.id) {
            // not at Google yet: kept here and sent once the insert has come back
            guard googleCalendar(event.calendarID) != nil else { throw NotGoogle() }
            if event.reminders.count > GoogleMapping.maxReminders { throw TooManyReminders() }
            local(event)
            openWrites[event.id]?.event = event
            waiting[event.id, default: Waiting()].edit = (event, notify, report ?? waiting[event.id]?.edit?.report)
            return event
        }
        guard let ref = list.refs[event.id], let current = list[event.id] else { throw NotGoogle() }
        let old = base ?? current, item = syncs[ref.cal]?.items[ref.gid], series = item?.recurringEventId
        // another account or a macOS calendar: not a Google write (nothing is sent)
        guard let target = googleCalendar(event.calendarID) else { throw NotGoogle() }
        let api = api, zone = zone, cal = ref.cal
        let resources = item?.attendees ?? []
        let defaults = calendars.first { $0.id == cal }?.defaultReminders ?? []
        let kept = GoogleMapping.keptReminders(item?.reminders, defaults: defaults)
        // Google refuses more: nothing is sent (no calendar move either, which would be half of the change)
        if old.reminders != event.reminders && event.reminders.count + kept.count > GoogleMapping.maxReminders { throw TooManyReminders() }
        if target != cal {
            // Another calendar of this account: `events.move` keeps the id, the guests and the Meet link; the other changes follow as a
            // patch. A series moves as a whole (Google moves no single occurrence); its times stay.
            var o = old
            o.calendarID = event.calendarID
            let meet = event.conferencing == GoogleMapping.newMeetLink && old.conferencing != event.conferencing
            if series != nil { (o.start, o.end, o.isAllDay, o.recurrence) = (event.start, event.end, event.isAllDay, event.recurrence) }
            let body = GoogleMapping.patch(old: o, new: event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil, resources: resources, kept: kept)
            let gid = ref.gid, id = event.id, main = series ?? gid
            aliases["\(target)/\(gid)"] = id
            local(event)
            run({
                var g = try await api.move(calendarID: cal, eventID: main, to: target, notify: notify)
                if let b = body { g = try await api.patch(calendarID: target, eventID: main, b, notify: notify, conference: meet) }
                return g
            }, on: main, shows: [id: event], report: report, done: { [weak self] g in
                guard let self else { return }
                self.aliases["\(cal)/\(gid)"] = nil
                guard let series else { self.removeG(cal, gid); self.upsert(target, g); return }
                for (k, x) in self.syncs[cal]?.items ?? [:] where x.recurringEventId == series { self.removeG(cal, k); self.upsert(target, k == g.id ? g : x) }
                self.scheduleResync()
            }, failed: { [weak self] in self?.aliases["\(target)/\(gid)"] = nil })
            return event
        }
        local(event)
        var failed: @MainActor () -> Void = {}
        /// Google took a rule change: the rule is read again (a read made while the write was on the way may have brought the old one).
        var ruleTaken: @MainActor () -> Void = {}
        let shows: [String: CalendarEvent?] = [event.id: event]
        if GoogleMapping.onlyReplyChanged(old: old, new: event) {
            let store: @MainActor (GEvent) -> Void = { [weak self] g in self?.upsert(cal, g) }
            // my reply: my own attendee entry only, nothing else of the guest list
            let me = event.attendees.first { $0.isMe }?.email ?? email
            let body = GoogleMapping.rsvp(selfEmail: me, status: event.status)
            let gid = span == .this ? ref.gid : series ?? ref.gid
            run({ try await api.patch(calendarID: cal, eventID: gid, body, notify: nil, conference: false) }, on: series ?? ref.gid, shows: shows, report: report,
                done: span == .this ? store : { [weak self] _ in self?.scheduleResync() }, failed: failed)
            return event
        }
        if old.recurrence != event.recurrence, let master = series {
            // this and following ends the old series (its rule gains an end): read it again instead of keeping the new rule
            let key = "\(cal)/\(master)", was = seriesRules[key]
            seriesRules[key] = span == .future ? nil : .some(event.recurrence)
            ruleVersions[key, default: 0] += 1
            let version = ruleVersions[key]
            ruleTaken = { [weak self] in self?.readRule(key) }
            // Google did not take it: the rule shown is the one before, unless a later change or read set it since
            failed = { [weak self] in if self?.ruleVersions[key] == version { self?.seriesRules[key] = was } }
        }
        let shift = SeriesShift(old: old, new: event, place: place(ref) ?? old.start, math: CalendarMath(timeZone: zone))
        let meet = event.conferencing == GoogleMapping.newMeetLink && old.conferencing != event.conferencing
        guard var body = GoogleMapping.patch(old: old, new: event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil, resources: resources, kept: kept) else { report?(nil); return event }
        if span == .this || old.seriesID == nil {
            let patch = body
            run({ try await api.patch(calendarID: cal, eventID: ref.gid, patch, notify: notify, conference: meet) }, on: series ?? ref.gid, shows: shows, report: report,
                done: { [weak self] g in self?.upsert(cal, g); ruleTaken() }, failed: failed)
            // a new rule: the next round brings the occurrences
            if body.recurrence != nil { scheduleResync() }
        } else if span == .future {
            // this and following: a new series from this occurrence with the change, then the old one ends the second before it
            let master = series ?? ref.gid, change = body, (cut, calZone) = cutoff(old, ref)
            run({
                try await api.split(cal, series: master, at: cut, change: change, shift: shift, defaults: defaults, zone: calZone, notify: notify)
            }, on: master, shows: shows, report: report, done: { [weak self] _ in ruleTaken(); self?.scheduleResync() }, failed: failed)
        } else {
            // the whole series: the main event, with the time shifted by as much as this occurrence moved
            let master = series ?? ref.gid
            let timesChanged = body.start != nil
            body.start = nil; body.end = nil
            let patch = body
            run({
                var p = patch
                if timesChanged || p.reminders != nil {
                    let m = try await api.get(calendarID: cal, eventID: master)
                    p = GoogleMapping.keeping(GoogleMapping.keptReminders(m.reminders, defaults: defaults), in: p)
                    if timesChanged, var (first, lines) = try GoogleMapping.moved(m, by: shift, following: false, newRule: p.recurrence != nil) {
                        if let lines { p.recurrence = lines }
                        if m.start?.dateTime != nil, let tz = m.start?.timeZone { first.timeZoneID = tz }
                        (p.start, p.end) = GoogleMapping.times(first, zone: zone)
                    }
                }
                return try await api.patch(calendarID: cal, eventID: master, p, notify: notify, conference: meet)
            }, on: master, shows: shows, report: report, done: { [weak self] _ in ruleTaken(); self?.scheduleResync() }, failed: failed)
        }
        return event
    }

    /// Where the rule put an occurrence: it may have been moved alone since.
    private func place(_ ref: (cal: String, gid: String)) -> Date? {
        syncs[ref.cal]?.items[ref.gid]?.originalStartTime.flatMap { GoogleMapping.date($0, zone: zone) }
    }
    /// Where a series is cut for this and following: at the occurrence's place, as the count and UNTIL go by places, not by moved starts.
    private func cutoff(_ e: CalendarEvent, _ ref: (cal: String, gid: String)) -> (Date, zone: TimeZone) {
        let own = calendars.first { $0.id == ref.cal }?.timeZone.flatMap(TimeZone.init(identifier:)) ?? zone
        var placed = e
        placed.start = place(ref) ?? e.start
        return (GoogleMapping.cutoff(placed, appZone: zone, calendarZone: own), own)
    }

    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws {
        Log.notice(.store, "google delete", .id(event.id), .span(span), .flag("notify", notify))
        if pendingInserts.contains(event.id) {
            dropLocal([event.id])
            openWrites[event.id]?.event = nil
            waiting[event.id, default: Waiting()].deleteNotify = notify
            return
        }
        guard let ref = list.refs[event.id] ?? insertedSeries(event.id) else { dropLocal([event.id]); return }
        let api = api, cal = ref.cal, gid = ref.gid, master = syncs[cal]?.items[gid]?.recurringEventId ?? gid
        if span == .this {
            dropLocal([event.id])
            run({ try await api.delete(calendarID: cal, eventID: gid, notify: notify) }, on: master, shows: [event.id: nil],
                done: { [weak self] in self?.removeG(cal, gid) }, failed: {})
            return
        }
        let sid = eventID(cal, master), from = place(ref) ?? event.start, (cut, _) = cutoff(event, ref)
        let removed = list.all.filter { e in e.id == event.id || e.seriesID == sid && (span == .all || (list.refs[e.id].flatMap(place) ?? e.start) >= from) }
        deletedSeries[event.id] = DeletedSeries(cal: cal, master: master, items: removed.compactMap { list.refs[$0.id].flatMap { syncs[cal]?.items[$0.gid] } }, events: removed)
        dropLocal(Set(removed.map(\.id)))
        run({ () -> [String]? in
            if span == .all { try await api.delete(calendarID: cal, eventID: master, notify: notify); return nil }
            // this and following: the series ends the second before this occurrence; its old rule is for the undo
            let old = try await api.get(calendarID: cal, eventID: master).recurrence ?? []
            try await api.endSeries(cal, series: master, rule: old, before: cut, notify: notify)
            return old
        }, on: master, shows: Dictionary(removed.map { ($0.id, CalendarEvent?.none) }, uniquingKeysWith: { a, _ in a }), done: { [weak self] rule in
            guard let self, let d = self.deletedSeries[event.id] else { return }
            for g in d.items { if let id = g.id { self.removeG(cal, id) } }
            self.deletedSeries[event.id]?.taken = true; self.deletedSeries[event.id]?.rule = rule
            if d.undone { self.restoreDeletedSeries(event) }
        }, failed: { [weak self] in self?.deletedSeries[event.id] = nil })
    }

    /// A series change: the next round brings the changed instances.
    func scheduleResync() {
        after(0.5) { [weak self] in
            guard let self else { return }
            if self.isSyncing { self.syncAgain = true } else { self.sync() }      // a running round may have read that calendar already
        }
    }

    /// Not after Remove: an answer still on the way must not bring the file back.
    private func saveCache() { if !isClosed { file?.save(.init(calendars: calendars, syncs: syncs)) } }
    func deleteCache() { file?.delete() }

    /// Work outside the store that the tests wait for (the People API read).
    func track(_ d: Int) { inFlight += d; tracked += d }
    private var tracked = 0

    /// Our own requests still on the way (writes), not a sync round or the People read: quit waits for them.
    var isWriting: Bool { inFlight > tracked + (isSyncing ? 1 : 0) }

    /// Tests: waits until every request has come back.
    func idle() async {
        while inFlight > 0 { try? await Task.sleep(nanoseconds: 2_000_000) }
        GoogleCacheFile.finish()
    }
}
