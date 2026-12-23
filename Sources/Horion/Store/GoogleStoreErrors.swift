import Foundation
import HorionKit

/// The parts of `GoogleStore` that need nothing private: its ids, its calendars as the app lists them, why a write fails, and where the disk
/// cache lives.
extension GoogleStore {
    nonisolated static let runLoopDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in
        RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { block() } }
    }
    /// For tests: a main-actor Task.
    nonisolated static let taskDeliver: @Sendable (@escaping @MainActor () -> Void) -> Void = { block in Task { @MainActor in block() } }

    var accountID: String { "google:\(email)" }
    func calendarKey(_ gcal: String) -> String { "google:\(email)/\(gcal)" }
    func googleCalendar(_ calendarID: String) -> String? {
        let p = "google:\(email)/"
        return calendarID.hasPrefix(p) ? String(calendarID.dropFirst(p.count)) : nil
    }
    func eventID(_ gcal: String, _ gid: String) -> String { "google:\(email)/\(gcal)/\(gid)" }

    var accounts: [CalendarAccount] {
        [CalendarAccount(id: accountID, name: email, calendars: calendars.filter { !$0.isBusyOnly }.map { c in
            CalendarInfo(id: calendarKey(c.id), accountID: accountID, title: c.title, colorHex: c.hex,
                         icon: c.accessRole == "reader" ? .feed : .standard, isDefault: c.primary == true,
                         isVisibleByDefault: c.isShown, isWritable: c.isWritable)
        })]
    }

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

    /// Why a sync round failed, in words. The events of the last good round stay.
    nonisolated static func syncReason(_ e: Error) -> String {
        switch e {
        case is URLError: "No connection to Google. You see the events of the last sync."
        case GoogleCalendarAPI.APIError.status(let code, _) where code >= 500 || code == 429: "Google is busy. Horion tries again in a minute."
        case GoogleCalendarAPI.APIError.status(let code, _): "Google did not give the calendars (error \(code)). Horion tries again in a minute."
        default: "Google did not give the calendars. Horion tries again in a minute."
        }
    }

    struct Cache: Codable, Sendable { var calendars: [GCalendarListEntry]; var syncs: [String: GoogleCalendarSync] }

    /// What a series delete took away. `taken`: Google answered it. `rule`: the lines "This and following" replaced.
    struct DeletedSeries { let cal: String, master: String, items: [GEvent]; var events: [CalendarEvent], rule: [String]? = nil, taken = false, undone = false }

    /// ~/Library/Application Support/Horion/google/<address>.json
    static func cacheURL(for email: String) -> URL? {
        guard let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        let safe = email.map { $0.isLetter || $0.isNumber || "@._-".contains($0) ? String($0) : "_" }.joined()
        return dir.appendingPathComponent("Horion/google/\(safe).json")
    }
}

/// An account's cache file. Written off the main thread, every account's writes one after the other.
struct GoogleCacheFile: Sendable {
    let url: URL
    private static let queue = DispatchQueue(label: "horion.google.cache", qos: .utility)

    func load() -> GoogleStore.Cache? {
        guard let d = Self.queue.sync(execute: { try? Data(contentsOf: url) }) else { return nil }
        do { return try JSONDecoder().decode(GoogleStore.Cache.self, from: d) } catch { Log.error(.store, "google cache unreadable", .error(error)); return nil }
    }
    func save(_ c: GoogleStore.Cache) {
        Self.queue.async {
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try JSONEncoder().encode(c).write(to: url, options: .atomic)
            } catch { Log.error(.store, "google cache not saved", .error(error)) }
        }
    }
    func delete() {
        Self.queue.sync {
            do { try FileManager.default.removeItem(at: url) } catch CocoaError.fileNoSuchFile {} catch { Log.error(.store, "google cache not deleted", .error(error)) }
        }
    }
    /// Returns once every write so far is on disk (quit, tests).
    static func finish() { queue.sync {} }
}

extension GoogleStore {
    var accounts: [CalendarAccount] {
        [CalendarAccount(id: accountID, name: email, calendars: calendars.filter { $0.accessRole != "freeBusyReader" }.map { c in
            CalendarInfo(id: calendarKey(c.id), accountID: accountID, title: c.summaryOverride ?? c.summary ?? c.id, colorHex: c.backgroundColor ?? "#5B8DEF",
                         icon: c.accessRole == "reader" ? .feed : .standard, isDefault: c.primary == true,
                         isVisibleByDefault: c.primary == true || c.selected == true && c.hidden != true, isWritable: c.accessRole == "owner" || c.accessRole == "writer")
        })]
    }

    /// The calendar's own notifications; its email reminders are Google's business.
    func defaultReminders(calendarID: String, allDay: Bool) -> [Int] {
        let cal = calendars.first { calendarKey($0.id) == calendarID }
        return Array(Set(GoogleMapping.popupMinutes(cal?.defaultReminders ?? []))).sorted()
    }
}

extension Array {
    /// The first place whose element fits, in a list where every one after it fits too.
    func partitionIndex(where fits: (Element) -> Bool) -> Int {
        var low = 0, high = count
        while low < high { let mid = (low + high) / 2; if fits(self[mid]) { high = mid } else { low = mid + 1 } }
        return low
    }
}
