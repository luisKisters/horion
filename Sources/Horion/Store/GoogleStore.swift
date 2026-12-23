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
    let zone: TimeZone
    private let cacheURL: URL?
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
    private var syncs: [String: GoogleCalendarSync] = [:]
    private var events: [CalendarEvent] = []
    private var byID: [String: CalendarEvent] = [:]
    private var uidCache: [String: Set<String>] = [:]
    /// Event id to (Google calendar id, Google event id).
    private var refs: [String: (cal: String, gid: String)] = [:]
    private(set) var inFlight = 0
    private(set) var isSyncing = false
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
    private var aliases: [String: String] = [:]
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
    /// Our writes that landed while a sync round ran: the round read the server before them, so they are applied again on top.
    private var writesDuringSync: [(cal: String, gid: String, event: GEvent?)] = []
    /// The rules of series whose main event was read (`loadRecurrence`), by "<calendar>/<main event id>": instances do not carry it.
    private var seriesRules: [String: Recurrence?] = [:]
    /// Counts the local rule changes and the reads of the main event per series: only the newest of them sets the rule.
    private var ruleVersions: [String: Int] = [:]
    /// The full-sync window around "now".
    var window: () -> DateInterval = { DateInterval(start: Date().addingTimeInterval(-400 * 86400), end: Date().addingTimeInterval(800 * 86400)) }

    init(email: String, api: GoogleCalendarAPI, zone: TimeZone = .current, cacheURL: URL? = nil) {
        self.email = email; self.api = api; self.zone = zone; self.cacheURL = cacheURL
        loadCache()
    }

    nonisolated static let runLoopDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { block() } }
    }
    /// For tests: a main-actor Task.
    nonisolated static let taskDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }

    // MARK: Ids

    var accountID: String { "google:\(email)" }
    func calendarKey(_ gcal: String) -> String { "google:\(email)/\(gcal)" }
    func googleCalendar(_ calendarID: String) -> String? {
        let p = "google:\(email)/"
        return calendarID.hasPrefix(p) ? String(calendarID.dropFirst(p.count)) : nil
    }
    func eventID(_ gcal: String, _ gid: String) -> String { "google:\(email)/\(gcal)/\(gid)" }

    // MARK: CalendarStore

    var accounts: [CalendarAccount] {
        [CalendarAccount(id: accountID, name: email, calendars: calendars.filter { $0.accessRole != "freeBusyReader" }.map { c in
            CalendarInfo(id: calendarKey(c.id), accountID: accountID, title: c.summaryOverride ?? c.summary ?? c.id, colorHex: c.backgroundColor ?? "#5B8DEF",
                         icon: c.accessRole == "reader" ? .feed : .standard, isDefault: c.primary == true,
                         isVisibleByDefault: c.primary == true || c.selected == true && c.hidden != true, isWritable: c.accessRole == "owner" || c.accessRole == "writer")
        })]
    }
    var teammates: [Teammate] { [] }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { calendars.first { $0.primary == true }.map { calendarKey($0.id) } }
    var canEditParticipants: Bool { true }
    var canSendUpdates: Bool { true }
    var canRespond: Bool { true }
    func canCreateMeetLinks(calendarID: String) -> Bool { true }
    /// Undo would put back one new event per occurrence (instances come expanded): a Google series delete has no undo.
    func canUndoSeriesDelete(calendarID: String) -> Bool { false }
    var coalescesTextEdits: Bool { true }

    func requestAccess() async {}
    /// ⌘R, focus and the 60 s poll.
    func refresh() { sync() }

    func events(in range: DateInterval) -> [CalendarEvent] {
        events.filter { $0.end > range.start && $0.start < range.end || ($0.start == $0.end && $0.start >= range.start && $0.start < range.end) }
    }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }
    func searchCorpus(around date: Date) -> [CalendarEvent] { events }
    /// Every event's iCalUID outside the `hidden` calendars (the composite store hides EventKit's CalDAV copies of them).
    func externalIDs(hiding hidden: Set<String>) -> Set<String> { Set(uidCache.filter { !hidden.contains($0.key) }.values.joined()) }
    func series(of event: CalendarEvent) -> [CalendarEvent] {
        guard let s = event.seriesID else { return [event] }
        return events.filter { $0.seriesID == s && $0.calendarID == event.calendarID }
    }

    // MARK: Sync

    struct SyncResult { var calendars: [GCalendarListEntry]; var syncs: [String: GoogleCalendarSync]; var errors: [String: String] }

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
                let cals = try await api.calendarList()
                var out: [String: GoogleCalendarSync] = [:]
                var errors: [String: String] = [:]
                for c in cals where c.accessRole != "freeBusyReader" {
                    var s = start[c.id] ?? GoogleCalendarSync()
                    do {
                        var resets = 0
                        while true {
                            let r = s.nextRequest()
                            do {
                                if s.apply(try await api.events(calendarID: c.id, request: r, window: r.isFull ? window : nil)) { break }
                            } catch GoogleCalendarAPI.APIError.gone {
                                Log.notice(.sync, "google sync token expired, full sync", .id(c.id))
                                s.gone()
                                resets += 1
                                if resets > 1 { throw GoogleCalendarAPI.APIError.gone }
                            }
                        }
                        out[c.id] = s
                    } catch GoogleCalendarAPI.APIError.needsReconnect {
                        throw GoogleCalendarAPI.APIError.needsReconnect
                    } catch {
                        Log.error(.sync, "google calendar did not sync", .id(c.id), .error(error))
                        errors[c.id] = "\(error)"
                    }
                }
                result = .success(SyncResult(calendars: cals, syncs: out, errors: errors))
            } catch { result = .failure(error) }
            self.deliverResult(result)
        }
    }

    nonisolated private func deliverResult(_ r: Result<SyncResult, Error>) {
        Self.runLoopDeliverOrCustom(self) { s in
            s.isSyncing = false
            s.inFlight -= 1
            guard !s.isClosed else { return }
            switch r {
            case .success(let res):
                Log.notice(.sync, "google round done", .id(s.accountID), .n("calendars", res.calendars.count), .n("failed", res.errors.count), .ms(since: s.syncStarted))
                s.calendars = res.calendars
                // per calendar into the live state: a calendar that failed keeps its own; our writes since the round began win
                var next: [String: GoogleCalendarSync] = [:]
                for c in res.calendars { if let v = res.syncs[c.id] { next[c.id] = v } else if let old = s.syncs[c.id] { next[c.id] = old } }
                for w in s.writesDuringSync {
                    if let g = w.event { next[w.cal, default: GoogleCalendarSync()].upsert(g) } else { next[w.cal]?.remove(w.gid) }
                }
                s.writesDuringSync = []
                var changedSeries: Set<String> = []
                for (cal, sync) in next {
                    let old = s.syncs[cal]?.items ?? [:]
                    for (gid, g) in sync.items where old[gid] != g { if let m = g.recurringEventId { changedSeries.insert("\(cal)/\(m)") } }
                    // our insert of a series answered with its main event; now that the round brought its occurrences, they replace it
                    let expanded = Set(sync.items.values.compactMap(\.recurringEventId))
                    for (gid, g) in sync.items where g.recurrence != nil && g.recurringEventId == nil && expanded.contains(gid) { next[cal]?.remove(gid) }
                }
                s.syncs = next
                // a series whose occurrences changed may have a new rule (changed elsewhere): its main event is read again
                for key in changedSeries where s.seriesRules[key] != nil {
                    let parts = key.split(separator: "/", maxSplits: 1).map(String.init)
                    s.readRule(key, cal: parts[0], master: parts[1])
                }
                s.calendarErrors = res.errors
                s.lastSync = Date(); s.needsReconnect = false
                s.lastError = res.errors.isEmpty ? nil : "\(res.errors.count) calendar\(res.errors.count == 1 ? "" : "s") did not sync"
                s.rebuild(); s.saveCache(); s.onChange?()
            case .failure(let e):
                Log.error(.sync, "google round failed", .id(s.accountID), .error(e), .ms(since: s.syncStarted))
                s.writesDuringSync = []
                if case GoogleCalendarAPI.APIError.needsReconnect = e { s.needsReconnect = true }
                s.lastError = Self.syncReason(e)
                s.onChange?()
            }
        }
    }

    /// Uses the store's own `deliver` (tests swap it).
    nonisolated private static func runLoopDeliverOrCustom(_ store: GoogleStore, _ block: @escaping @MainActor (GoogleStore) -> Void) {
        store.deliver { block(store) }
    }

    /// The events from every calendar's sync state, mapped.
    private func rebuild() {
        var out: [CalendarEvent] = []
        refs.removeAll()
        for c in calendars {
            guard let s = syncs[c.id] else { continue }
            // the calendar's own list first: it keeps each reminder's method, also in a cache written before email reminders were left out
            let defaults = c.defaultReminders.map(GoogleMapping.popupMinutes) ?? s.defaultReminders
            for (gid, g) in s.items {
                let id = aliases["\(c.id)/\(gid)"] ?? eventID(c.id, gid)
                guard var e = GoogleMapping.event(g, id: id, calendarID: calendarKey(c.id), defaultReminders: defaults, zone: zone, seriesPrefix: calendarKey(c.id) + "/") else { continue }
                if e.recurrence == nil, let sid = g.recurringEventId, let r = seriesRules["\(c.id)/\(sid)"] { e.recurrence = r }
                out.append(e)
                refs[id] = (c.id, gid)
            }
        }
        if !openWrites.isEmpty { out.removeAll { openWrites[$0.id] != nil }; out += openWrites.values.compactMap(\.event) }
        events = out.sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
        byID = Dictionary(events.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        uidCache = [:]
        for e in events { if let u = e.externalID { uidCache[e.calendarID, default: []].insert(u) } }
    }

    // MARK: Writes

    /// Runs one request in the background; `done` gets the answer on the main actor, `failed` restores the local copy.
    /// `shows`: the local copies of this write, kept over rebuilds until its answer. `report`: told how it went, instead of `onError`.
    private func run<T: Sendable>(_ work: @escaping @Sendable () async throws -> T, shows: [String: CalendarEvent?] = [:], report: Report? = nil,
                                  done: @escaping @MainActor (T) -> Void, failed: @escaping @MainActor () -> Void) {
        inFlight += 1
        lastToken += 1
        let token = lastToken
        for (id, e) in shows { openWrites[id] = (token, e) }
        let log = api.log
        let before = log.count
        let started = ContinuousClock.now, first = shows.keys.first ?? ""   // one of the events of a series write
        Task.detached {
            let r: Result<T, Error>
            do { r = .success(try await work()) } catch { r = .failure(error) }
            Self.runLoopDeliverOrCustom(self) { s in
                s.inFlight -= 1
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
                s.rebuild(); s.saveCache(); s.onChange?()
                report?(why)
            }
        }
    }

    /// Our own write into the sync state (and into the list a running round re-applies).
    private func upsert(_ cal: String, _ g: GEvent) {
        syncs[cal, default: GoogleCalendarSync()].upsert(g)
        if isSyncing, let id = g.id { writesDuringSync.append((cal, id, g)) }
    }
    private func removeG(_ cal: String, _ gid: String) {
        syncs[cal]?.remove(gid)
        if isSyncing { writesDuringSync.append((cal, gid, nil)) }
    }

    private func logRequest(_ line: String) {
        requestLog.append(line)
        if requestLog.count > 50 { requestLog.removeFirst(requestLog.count - 50) }
        onRequest?(line)
    }

    private func local(_ e: CalendarEvent) {
        let from = byID[e.id]?.calendarID
        events.removeAll { $0.id == e.id }
        let i = events.firstIndex { $0.start > e.start } ?? events.count
        events.insert(e, at: i)
        byID[e.id] = e
        // moved to another calendar: its iCalUID moves along at once (a hidden calendar's UIDs hide no EventKit copies)
        if let from, from != e.calendarID {
            for c in [from, e.calendarID] { uidCache[c] = Set(events.lazy.filter { $0.calendarID == c }.compactMap(\.externalID)) }
        }
        onChange?()
    }
    private func dropLocal(_ id: String) {
        events.removeAll { $0.id == id }
        byID[id] = nil
        onChange?()
    }

    /// Without `notify` nobody is emailed (undo puts an event back this way).
    func create(_ event: CalendarEvent) throws -> CalendarEvent { try create(event, notify: false) }

    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent {
        guard let cal = googleCalendar(event.calendarID) else { throw NotGoogle() }
        if event.reminders.count > GoogleMapping.maxReminders { throw TooManyReminders() }
        let meet = event.conferencing == GoogleMapping.newMeetLink
        let body = GoogleMapping.body(event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil)
        var temp = event
        temp.id = eventID(cal, "local-" + UUID().uuidString)
        let tempID = temp.id
        pendingInserts.insert(tempID)
        Log.notice(.store, "google create", .id(tempID), .flag("notify", notify))
        local(temp)
        let api = api
        if body.recurrence != nil { after(1) { [weak self] in self?.sync() } }
        run({ try await api.insert(calendarID: cal, body, notify: notify, conference: meet) }, shows: [tempID: temp],
            done: { [weak self] g in
                guard let self else { return }
                self.pendingInserts.remove(tempID)
                if let gid = g.id { self.aliases["\(cal)/\(gid)"] = tempID }
                self.upsert(cal, g)
                self.rebuild()
                // what happened to it while the insert was on the way
                if let w = self.waiting.removeValue(forKey: tempID), let now = self.byID[tempID] {
                    do {
                        if let n = w.deleteNotify { try self.delete(now, span: .this, notify: n) }
                        else if let edit = w.edit { var e = edit.event; e.id = tempID; _ = try self.write(e, span: .this, notify: edit.notify, base: nil, report: edit.report) }
                    } catch {
                        // a held send waits for this answer (else it stays "sending")
                        Log.error(.store, "google held write failed", .id(tempID), .error(error)); w.edit?.report?((error as? LocalizedError)?.errorDescription ?? Self.reason(error))
                    }
                }
            },
            failed: { [weak self] in
                // what was typed, with edits made while the insert was on the way; nothing when it was deleted meanwhile (also undo)
                var back = self?.waiting[tempID]?.edit?.event ?? self?.byID[tempID] ?? event; back.id = event.id   // a sync round drops byID
                let deleted = self?.waiting[tempID]?.deleteNotify != nil
                self?.pendingInserts.remove(tempID)
                self?.waiting.removeValue(forKey: tempID)?.edit?.report?("Google did not take the new event")
                self?.dropLocal(tempID)
                if !deleted { self?.onInsertFailed?(back, tempID) }
            })
        return temp
    }

    func update(_ event: CalendarEvent, span: EditSpan) throws -> CalendarEvent { try update(event, span: span, notify: false) }

    func update(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws -> CalendarEvent {
        try write(event, span: span, notify: notify, base: nil, report: nil)
    }

    /// A held change: compared with the copy the edit started from. A changed guest list is Google's list now with my own adds,
    /// removals and changes, so guests that others added stay and every guest keeps the reply Google has.
    func send(_ edited: CalendarEvent, base: CalendarEvent, span: EditSpan, notify: Bool, done: @escaping Report) throws {
        var e = edited
        let key = { (a: Attendee) in a.email.lowercased() }
        let guests = { (e: CalendarEvent) in e.attendees.map { [key($0), $0.name ?? "", "\($0.isOptional)"] } }
        if guests(base) != guests(edited), let now = byID[e.id] {
            let before = Dictionary(base.attendees.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
            let mine = Set(edited.attendees.map(key))
            var list = now.attendees.filter { mine.contains(key($0)) || before[key($0)] == nil }
            for a in edited.attendees {
                if let i = list.firstIndex(where: { key($0) == key(a) }) {
                    if let b = before[key(a)], b.name != a.name || b.isOptional != a.isOptional { list[i].name = a.name; list[i].isOptional = a.isOptional }
                } else if before[key(a)] == nil {
                    list.append(a)
                }
            }
            e.attendees = list
        }
        _ = try write(e, span: span, notify: notify, base: base, report: done)
    }

    /// `base`: what the change is compared with (nil: the event as it is here now). `report`: told how it went.
    private func write(_ event: CalendarEvent, span: EditSpan, notify: Bool, base: CalendarEvent?, report: Report?) throws -> CalendarEvent {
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
        guard let ref = refs[event.id], let current = byID[event.id] else { throw NotGoogle() }
        let old = base ?? current
        // another account or a macOS calendar: not a Google write (nothing is sent)
        guard let target = googleCalendar(event.calendarID) else { throw NotGoogle() }
        let api = api, zone = zone, cal = ref.cal
        let resources = syncs[cal]?.items[ref.gid]?.attendees ?? []
        let defaults = calendars.first { $0.id == cal }?.defaultReminders ?? []
        let kept = GoogleMapping.keptReminders(syncs[cal]?.items[ref.gid]?.reminders, defaults: defaults)
        // Google refuses more: nothing is sent (no calendar move either, which would be half of the change)
        if old.reminders != event.reminders && event.reminders.count + kept.count > GoogleMapping.maxReminders { throw TooManyReminders() }
        if target != cal {
            // another calendar of this account: `events.move` keeps the id, the guests and the Meet link; the other changes follow as a patch
            var o = old
            o.calendarID = event.calendarID
            let meet = event.conferencing == GoogleMapping.newMeetLink && old.conferencing != event.conferencing
            let body = GoogleMapping.patch(old: o, new: event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil, resources: resources, kept: kept)
            let gid = ref.gid, id = event.id
            aliases["\(target)/\(gid)"] = id
            local(event)
            run({
                var g = try await api.move(calendarID: cal, eventID: gid, to: target, notify: notify)
                if let b = body { g = try await api.patch(calendarID: target, eventID: gid, b, notify: notify, conference: meet) }
                return g
            }, shows: [id: event], report: report, done: { [weak self] g in
                self?.removeG(cal, gid)
                self?.upsert(target, g)
            }, failed: { [weak self] in
                self?.aliases["\(target)/\(gid)"] = nil
                self?.local(current)
            })
            return event
        }
        local(event)
        var restore: @MainActor () -> Void = { [weak self] in self?.local(current) }
        /// Google took a rule change: the rule is read again (a read made while the write was on the way may have brought the old one).
        var ruleTaken: @MainActor () -> Void = {}
        let shows: [String: CalendarEvent?] = [event.id: event]
        if GoogleMapping.onlyReplyChanged(old: old, new: event) {
            let store: @MainActor (GEvent) -> Void = { [weak self] g in self?.upsert(cal, g) }
            // my reply: my own attendee entry only, nothing else of the guest list
            let me = event.attendees.first { $0.isMe }?.email ?? email
            let body = GoogleMapping.rsvp(selfEmail: me, status: event.status)
            let gid = span == .this ? ref.gid : (syncs[cal]?.items[ref.gid]?.recurringEventId ?? ref.gid)
            run({ try await api.patch(calendarID: cal, eventID: gid, body, notify: nil, conference: false) }, shows: shows, report: report,
                done: span == .this ? store : { [weak self] _ in self?.scheduleResync() }, failed: restore)
            return event
        }
        if old.recurrence != event.recurrence, let master = syncs[cal]?.items[ref.gid]?.recurringEventId {
            // this and following ends the old series (its rule gains an end): read it again instead of keeping the new rule
            let key = "\(cal)/\(master)", was = seriesRules[key]
            seriesRules[key] = span == .future ? nil : .some(event.recurrence)
            ruleVersions[key, default: 0] += 1
            let version = ruleVersions[key]
            ruleTaken = { [weak self] in self?.readRule(key, cal: cal, master: master) }
            // Google did not take it: the rule shown is the one before, unless a later change or read set it since
            restore = { [weak self] in
                if self?.ruleVersions[key] == version { self?.seriesRules[key] = was }
                self?.local(current)
            }
        }
        let meet = event.conferencing == GoogleMapping.newMeetLink && old.conferencing != event.conferencing
        guard var body = GoogleMapping.patch(old: old, new: event, zone: zone, meetRequestID: meet ? UUID().uuidString : nil, resources: resources, kept: kept) else { report?(nil); return event }
        if span == .this || old.seriesID == nil {
            let patch = body
            run({ try await api.patch(calendarID: cal, eventID: ref.gid, patch, notify: notify, conference: meet) }, shows: shows, report: report,
                done: { [weak self] g in self?.upsert(cal, g); ruleTaken() }, failed: restore)
            // a new rule: the next round brings the occurrences
            if body.recurrence != nil { scheduleResync() }
        } else if span == .future {
            // this and following: a new series from this occurrence with the change, then the old one ends the second before it
            let master = syncs[cal]?.items[ref.gid]?.recurringEventId ?? ref.gid
            let calZone = calendars.first { $0.id == cal }?.timeZone.flatMap(TimeZone.init(identifier:)) ?? zone
            // a moved occurrence splits at its place in the series: the count and UNTIL go by places, not by moved starts
            var placed = old
            if let o = syncs[cal]?.items[ref.gid]?.originalStartTime.flatMap({ GoogleMapping.date($0, zone: zone) }) { placed.start = o }
            let cut = GoogleMapping.cutoff(placed, appZone: zone, calendarZone: calZone)
            let (start, end) = GoogleMapping.times(event, zone: zone), until = cut.addingTimeInterval(-1), change = body
            run({
                let m = try await api.get(calendarID: cal, eventID: master)
                let lines = m.recurrence ?? []
                var past = 0
                if change.recurrence == nil && RRule.hasCount(lines) {
                    // dates without a zone are in the series' zone
                    let rz = TimeZone(identifier: m.start?.timeZone ?? "") ?? calZone
                    past = RRule.positions(instances: try await api.instanceCount(calendarID: cal, eventID: master, before: cut, zone: rz), lines: lines, before: cut, zone: rz)
                }
                let made = GoogleMapping.following(m, change: GoogleMapping.keeping(GoogleMapping.keptReminders(m.reminders, defaults: defaults), in: change), start: start, end: end, past: past)
                let g = try await api.insert(calendarID: cal, made, notify: notify, conference: made.conferenceData != nil)
                let ended = RRule.ended(m.recurrence ?? [], until: until)
                do {
                    _ = try await api.patch(calendarID: cal, eventID: master, GEvent(recurrence: ended), notify: false, conference: false)
                } catch {
                    // the answer may be lost although the old series ended: read it again, and delete the new series only when
                    // the old one surely did not end (so a second Send does not make a third series)
                    guard let now = try? await api.get(calendarID: cal, eventID: master) else { throw error }
                    guard now.recurrence == m.recurrence else { return g }
                    if let id = g.id {
                        do { try await api.delete(calendarID: cal, eventID: id, notify: notify) } catch { Log.error(.google, "google undo of new series failed", .id(id), .error(error)) }
                    }
                    throw error
                }
                return g
            }, shows: shows, report: report, done: { [weak self] _ in ruleTaken(); self?.scheduleResync() }, failed: restore)
        } else {
            // the whole series: the main event, with the time shifted by as much as this occurrence moved
            let master = syncs[cal]?.items[ref.gid]?.recurringEventId ?? ref.gid
            let shift = event.start.timeIntervalSince(old.start), length = event.end.timeIntervalSince(event.start)
            let timesChanged = body.start != nil
            body.start = nil; body.end = nil
            let patch = body
            run({
                var p = patch
                if timesChanged || p.reminders != nil {
                    let m = try await api.get(calendarID: cal, eventID: master)
                    p = GoogleMapping.keeping(GoogleMapping.keptReminders(m.reminders, defaults: defaults), in: p)
                    if timesChanged, let s = m.start.flatMap({ GoogleMapping.date($0, zone: zone) }) {
                        let ns = s.addingTimeInterval(shift), tz = TimeZone(identifier: m.start?.timeZone ?? "") ?? zone
                        p.start = GDateTime(dateTime: RFC3339.string(ns, zone: tz), timeZone: tz.identifier)
                        p.end = GDateTime(dateTime: RFC3339.string(ns.addingTimeInterval(length), zone: tz), timeZone: tz.identifier)
                    }
                }
                return try await api.patch(calendarID: cal, eventID: master, p, notify: notify, conference: meet)
            }, shows: shows, report: report, done: { [weak self] _ in ruleTaken(); self?.scheduleResync() }, failed: restore)
        }
        return event
    }

    func delete(_ event: CalendarEvent, span: EditSpan) throws { try delete(event, span: span, notify: false) }

    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws {
        Log.notice(.store, "google delete", .id(event.id), .span(span), .flag("notify", notify))
        if pendingInserts.contains(event.id) {
            dropLocal(event.id)
            openWrites[event.id]?.event = nil
            waiting[event.id, default: Waiting()].deleteNotify = notify
            return
        }
        guard let ref = refs[event.id] else { dropLocal(event.id); return }
        let api = api, cal = ref.cal
        let removed = span == .this ? [event] : series(of: byID[event.id] ?? event).filter { span == .all || $0.start >= event.start }
        for e in removed { dropLocal(e.id) }
        let restore: @MainActor () -> Void = { [weak self] in for e in removed { self?.local(e) } }
        let shows = Dictionary(removed.map { ($0.id, CalendarEvent?.none) }, uniquingKeysWith: { a, _ in a })
        let master = syncs[cal]?.items[ref.gid]?.recurringEventId ?? ref.gid
        switch span {
        case .this:
            run({ try await api.delete(calendarID: cal, eventID: ref.gid, notify: notify) }, shows: shows, done: { [weak self] in self?.removeG(cal, ref.gid) }, failed: restore)
        case .all:
            run({ try await api.delete(calendarID: cal, eventID: master, notify: notify) }, shows: shows, done: { [weak self] in
                guard let self else { return }
                for e in removed { if let r = self.refs[e.id] { self.removeG(cal, r.gid) } }
            }, failed: restore)
        case .future:
            // this and following: the series ends the second before this occurrence
            let until = event.start.addingTimeInterval(-1)
            run({
                let m = try await api.get(calendarID: cal, eventID: master)
                let rules = RRule.ended(m.recurrence ?? [], until: until)
                return try await api.patch(calendarID: cal, eventID: master, GEvent(recurrence: rules), notify: notify, conference: false)
            }, shows: shows, done: { [weak self] _ in
                guard let self else { return }
                for e in removed { if let r = self.refs[e.id] { self.removeG(cal, r.gid) } }
            }, failed: restore)
        }
    }

    /// The Repeat row of an instance: its rule is on the series' main event, read once.
    func loadRecurrence(_ event: CalendarEvent) {
        guard event.recurrence == nil, let ref = refs[event.id], let master = syncs[ref.cal]?.items[ref.gid]?.recurringEventId else { return }
        let key = "\(ref.cal)/\(master)"
        guard seriesRules[key] == nil else { return }
        seriesRules[key] = .some(nil)       // asked: not again while the answer is on the way
        readRule(key, cal: ref.cal, master: master)
    }

    /// Reads a series' rule from its main event. A local rule change or a later read made while the read is on the way wins. A
    /// failed read is asked again next time.
    private func readRule(_ key: String, cal: String, master: String) {
        ruleVersions[key, default: 0] += 1
        let api = api, version = ruleVersions[key]
        run({ try await api.get(calendarID: cal, eventID: master) }, done: { [weak self] g in
            guard let self, self.ruleVersions[key] == version else { return }
            self.seriesRules[key] = RRule.recurrence(g.recurrence ?? [])
            self.rebuild()
            self.onChange?()
        }, failed: { [weak self] in
            // a first read is asked again next time; a rule read before stays
            if let self, self.ruleVersions[key] == version, self.seriesRules[key] == .some(nil) { self.seriesRules[key] = nil }
        })
    }

    /// A series change: the next round brings the changed instances.
    private func scheduleResync() {
        after(0.5) { [weak self] in self?.sync() }
    }

    /// Work outside the store that the tests wait for (the People API read).
    func track(_ d: Int) { inFlight += d; tracked += d }
    private var tracked = 0

    /// Our own requests still on the way (writes), not a sync round or the People read: quit waits for them.
    var isWriting: Bool { inFlight > tracked + (isSyncing ? 1 : 0) }

    var isIdleNow: Bool { inFlight == 0 }

    /// Tests: waits until every request has come back.
    func idle() async {
        while inFlight > 0 { try? await Task.sleep(nanoseconds: 2_000_000) }
    }

    // MARK: Disk cache

    private func loadCache() {
        guard let u = cacheURL, let d = try? Data(contentsOf: u) else { return }
        let c: Cache
        do { c = try JSONDecoder().decode(Cache.self, from: d) } catch { Log.error(.store, "google cache unreadable", .id(accountID), .error(error)); return }
        calendars = c.calendars; syncs = c.syncs
        rebuild()
    }

    private func saveCache() {
        guard !isClosed, let u = cacheURL else { return }
        do {
            let d = try JSONEncoder().encode(Cache(calendars: calendars, syncs: syncs))
            try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
            try d.write(to: u, options: .atomic)
        } catch { Log.error(.store, "google cache not saved", .id(accountID), .error(error)) }
    }

    func deleteCache() {
        guard let u = cacheURL else { return }
        do { try FileManager.default.removeItem(at: u) } catch CocoaError.fileNoSuchFile {} catch { Log.error(.store, "google cache not deleted", .id(accountID), .error(error)) }
    }
}
