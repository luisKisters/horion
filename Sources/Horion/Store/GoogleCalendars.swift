import Foundation
import HorionKit

/// An account's calendars as the app lists them, the ids the app knows them and their events by, and what a Google account can do.
extension GoogleStore {
    var teammates: [Teammate] { [] }
    var authorization: StoreAuthorization { .authorized }
    var canEditParticipants: Bool { true }
    var canSendUpdates: Bool { true }
    var canRespond: Bool { true }
    func canCreateMeetLinks(calendarID: String) -> Bool { true }
    var coalescesTextEdits: Bool { true }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }

    var accountID: String { "google:\(email)" }
    func calendarKey(_ gcal: String) -> String { "google:\(email)/\(gcal)" }
    func googleCalendar(_ calendarID: String) -> String? {
        let p = "google:\(email)/"
        return calendarID.hasPrefix(p) ? String(calendarID.dropFirst(p.count)) : nil
    }
    func eventID(_ gcal: String, _ gid: String) -> String { "google:\(email)/\(gcal)/\(gid)" }

    var accounts: [CalendarAccount] {
        [CalendarAccount(id: accountID, name: email, calendars: calendars.map { c in
            CalendarInfo(id: calendarKey(c.id), accountID: accountID, title: c.title, colorHex: c.hex,
                         icon: !c.isWritable ? .feed : .standard, isDefault: c.primary == true,
                         isVisibleByDefault: c.isShown, isWritable: c.isWritable, isBusyOnly: c.isBusyOnly)
        })]
    }

    var defaultCalendarID: String? { calendars.first { $0.primary == true }.map { calendarKey($0.id) } }

    /// The calendar's events are here (also from the cache). Before its first sync another copy of it shows, if there is one.
    func hasSynced(_ gcal: String) -> Bool { syncs[gcal]?.syncToken != nil }
    /// Whether an event with this iCalUID is in a calendar outside `hidden` (the composite store hides EventKit's CalDAV copy of it).
    func has(externalID uid: String, hiding hidden: Set<String>) -> Bool { list.uids.contains { $0.value.contains(uid) && !hidden.contains($0.key) } }

    /// The calendar's own notifications; its email reminders are Google's business.
    func defaultReminders(calendarID: String, allDay: Bool) -> [Int] {
        let cal = calendars.first { calendarKey($0.id) == calendarID }
        return Array(Set(GoogleMapping.popupMinutes(cal?.defaultReminders ?? []))).sorted()
    }
}
