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

    nonisolated static let blockedText = "Google blocks Horion here. Ask this account\u{2019}s admin."

    /// Why a sync round failed, in words. The events of the last good round stay, when there was one.
    func syncReason(_ e: Error) -> String {
        switch e {
        case let e as URLError:
            (e.code == .timedOut ? "Google does not answer." : "No connection to Google.") + (syncs.isEmpty ? " Horion tries again in a minute." : " You see the events of the last sync.")
        case let e as GoogleCalendarAPI.APIError where e.isBusy: "Google is busy. Horion tries again in a minute."
        case let e as GoogleCalendarAPI.APIError where e.isBlocked: Self.blockedText
        case GoogleCalendarAPI.APIError.status(let code, _): "Google did not give the calendars (error \(code)). Horion tries again in a minute."
        default: "Google did not give the calendars. Horion tries again in a minute."
        }
    }
}
