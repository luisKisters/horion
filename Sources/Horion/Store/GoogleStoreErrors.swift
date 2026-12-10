import Foundation
import HorionKit

/// The parts of `GoogleStore` that use none of its state: why a write fails, and where the disk cache lives.
extension GoogleStore {
    struct NotGoogle: Error {}
    struct TooManyReminders: LocalizedError {
        var errorDescription: String? { "Google keeps at most \(GoogleMapping.maxReminders) reminders, email reminders included" }
    }

    /// Why a write failed, in words.
    nonisolated static func reason(_ e: Error) -> String {
        switch e {
        case is URLError: "No connection to Google"
        case GoogleCalendarAPI.APIError.status(let code, _): "Google did not take the change (error \(code))"
        default: "Google did not take the change"
        }
    }

    struct Cache: Codable { var calendars: [GCalendarListEntry]; var syncs: [String: GoogleCalendarSync] }

    /// ~/Library/Application Support/Horion/google/<address>.json
    static func cacheURL(for email: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let safe = email.map { $0.isLetter || $0.isNumber || "@._-".contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent("Horion/google/\(safe).json")
    }
}
