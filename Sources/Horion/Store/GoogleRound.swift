import Foundation
import HorionKit

/// What one sync round reads from Google, off the main thread.
extension GoogleStore {
    struct SyncResult { var calendars: [GCalendarListEntry]; var syncs: [String: GoogleCalendarSync]; var errors: [String: String] }

    /// The calendar list, then the changes of every calendar, a few at a time: one after the other, each would wait for all before it.
    nonisolated static func fetch(_ api: GoogleCalendarAPI, since start: [String: GoogleCalendarSync], window: DateInterval) async throws -> SyncResult {
        var out = SyncResult(calendars: try await api.calendarList(), syncs: [:], errors: [:])
        try await withThrowingTaskGroup(of: (String, Result<GoogleCalendarSync, Error>).self) { group in
            var left = out.calendars.filter { $0.accessRole != "freeBusyReader" }.map(\.id)[...]
            func startNext() {
                guard let id = left.popFirst() else { return }
                group.addTask { (id, await changes(of: id, since: start[id] ?? GoogleCalendarSync(), api: api, window: window)) }
            }
            for _ in 0..<4 { startNext() }
            while let (id, r) = try await group.next() {
                switch r {
                case .success(let s): out.syncs[id] = s
                case .failure(GoogleCalendarAPI.APIError.needsReconnect): throw GoogleCalendarAPI.APIError.needsReconnect
                case .failure(let e):
                    Log.error(.sync, "google calendar did not sync", .id(id), .error(e))
                    out.errors[id] = "\(e)"
                }
                startNext()
            }
        }
        return out
    }

    /// One calendar's changes since its sync token, every page (410: in full again, once).
    nonisolated private static func changes(of id: String, since start: GoogleCalendarSync, api: GoogleCalendarAPI, window: DateInterval) async -> Result<GoogleCalendarSync, Error> {
        var s = start, resets = 0
        do {
            while true {
                let r = s.nextRequest()
                do {
                    if s.apply(try await api.events(calendarID: id, request: r, window: r.isFull ? window : nil)) { return .success(s) }
                } catch GoogleCalendarAPI.APIError.gone where resets == 0 {
                    Log.notice(.sync, "google sync token expired, full sync", .id(id))
                    s.gone()
                    resets += 1
                }
            }
        } catch { return .failure(error) }
    }
}
