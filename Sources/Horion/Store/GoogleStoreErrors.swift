import Foundation
import HorionKit

/// Why a write or a sync round fails, in words.
extension GoogleStore {
    struct NotGoogle: Error {}
    struct TooManyReminders: LocalizedError {
        var errorDescription: String? { "Google keeps at most \(GoogleMapping.maxReminders) reminders, email reminders included" }
    }

    /// Why a write failed, in words.
    nonisolated static func reason(_ e: Error) -> String {
        switch e {
        case let e as SeriesShift.CannotMove: e.errorDescription!
        case is URLError: "No connection to Google"
        case GoogleCalendarAPI.APIError.status(let code, _): "Google did not take the change (error \(code))"
        default: "Google did not take the change"
        }
    }

    /// Why a sync round failed, in words. The events of the last good round stay.
    nonisolated static func syncReason(_ e: Error) -> String {
        switch e {
        case is URLError: "No connection to Google. You see the events of the last sync."
        case GoogleCalendarAPI.APIError.status(let code, _) where code >= 500 || code == 429: "Google is busy. Horion tries again in a minute."
        case GoogleCalendarAPI.APIError.status(let code, _): "Google did not give the calendars (error \(code)). Horion tries again in a minute."
        default: "Google did not give the calendars. Horion tries again in a minute."
        }
    }
}
