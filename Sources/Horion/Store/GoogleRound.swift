import Foundation
import HorionKit

/// What one sync round reads from Google, off the main thread, and how answers come back to it.
extension GoogleStore {
    nonisolated static let runLoopDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { block() } }
    }
    /// For tests: a main-actor Task.
    nonisolated static let taskDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }

    /// Uses the store's own `deliver` (tests swap it).
    nonisolated static func runLoopDeliverOrCustom(_ store: GoogleStore, _ block: @escaping @MainActor (GoogleStore) -> Void) {
        store.deliver { block(store) }
    }

    /// Before the round's result takes the place of `syncs`. My invitations come into the main calendar; a shared one gets its owner's.
    func noteNewInvitations(_ calendars: [GCalendarListEntry], _ next: [String: GoogleCalendarSync]) {
        guard let main = calendars.first(where: { $0.primary == true })?.id, let sync = next[main] else { return }
        for uid in Invitations.added(from: syncs[main], to: sync) { newInvitations[uid] = calendarKey(main) }
    }

    struct SyncResult {
        var calendars: [GCalendarListEntry], syncs: [String: GoogleCalendarSync] = [:], errors: [String: String] = [:]
        var offline = false
        /// Google does not give these calendars' events (403, 404): waiting for them has no end.
        var refused: Set<String> = []
    }
    /// A calendar's first sync, or nil with the list alone.
    typealias Part = @Sendable ([GCalendarListEntry], (id: String, sync: GoogleCalendarSync)?) -> Void

    /// A full sync covers a window around its day, and Google keeps to that window later. So it is done again now and then, else
    /// the days ahead would run out one day.
    nonisolated static let fullEvery: TimeInterval = 90 * 86400

    /// The calendar list, then the changes of every calendar, a few at a time: one after the other, each would wait for all before it.
    /// `part`: what is new before the round is over: the list, then each calendar that never synced before, so a large account fills in
    /// calendar by calendar and a stopped round keeps what it had.
    nonisolated static func fetch(_ api: GoogleCalendarAPI, since start: [String: GoogleCalendarSync], window: DateInterval, part: @escaping Part) async throws -> SyncResult {
        var out = SyncResult(calendars: try await api.calendarList())
        part(out.calendars, nil)
        try await withThrowingTaskGroup(of: (String, Result<GoogleCalendarSync, Error>).self) { group in
            // the main calendar and the ticked ones first
            var left = (out.calendars.filter(\.isShown) + out.calendars.filter { !$0.isShown })[...]
            func startNext() {
                guard let c = left.popFirst() else { return }
                var s = start[c.id] ?? GoogleCalendarSync()
                if s.syncToken != nil, (s.busyOnly ?? false) != c.isBusyOnly { s.restart() }
                s.busyOnly = c.isBusyOnly
                group.addTask { [s] in (c.id, await changes(of: c.id, since: s, api: api, window: window)) }
            }
            for _ in 0..<4 { startNext() }
            while let (id, r) = try await group.next() {
                switch r {
                case .success(let s):
                    out.syncs[id] = s
                    if start[id]?.syncToken == nil { part(out.calendars, (id, s)) }
                case .failure(GoogleCalendarAPI.APIError.needsReconnect): throw GoogleCalendarAPI.APIError.needsReconnect
                case .failure(let e):
                    Log.error(.sync, "google calendar did not sync", .id(id), .error(e))
                    out.errors[id] = "\(e)"
                    switch e {
                    case let e as GoogleCalendarAPI.APIError where e.isBusy: break
                    case GoogleCalendarAPI.APIError.status(403, _), GoogleCalendarAPI.APIError.status(404, _): out.refused.insert(id)
                    case let e as URLError where [.notConnectedToInternet, .networkConnectionLost].contains(e.code): out.offline = true
                    default: break
                    }
                }
                startNext()
            }
        }
        return out
    }

    /// One calendar's changes since its sync token, every page (410: in full again, once).
    nonisolated private static func changes(of id: String, since start: GoogleCalendarSync, api: GoogleCalendarAPI, window: DateInterval) async -> Result<GoogleCalendarSync, Error> {
        var s = start, resets = 0
        if s.syncToken != nil, s.fullAt.map({ -$0.timeIntervalSinceNow > fullEvery }) ?? true { s.restart() }
        do {
            while true {
                let r = s.nextRequest()
                do {
                    if s.apply(try await api.events(calendarID: id, request: r, window: r.isFull ? window : nil)) {
                        if r.isFull { s.fullAt = Date() }
                        return .success(s)
                    }
                } catch GoogleCalendarAPI.APIError.gone where resets == 0 {
                    Log.notice(.sync, "google sync token expired, full sync", .id(id))
                    s.restart()
                    resets += 1
                }
            }
        } catch { return .failure(error) }
    }
}
