import Foundation

public enum Invitations {
    /// Invitations I have not answered, soonest first: not over yet, sent by someone else, one per series (its next occurrence).
    public static func open(_ events: [CalendarEvent], now: Date) -> [CalendarEvent] {
        var series: Set<String> = []
        return events.filter { $0.status == .needsAction && $0.end > now && !$0.iAmOrganizer && $0.attendees.contains(where: \.isMe) }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.id < $1.id }
            .filter { $0.seriesID.map { series.insert($0).inserted } ?? true }
    }

    // MARK: The notification of a new one

    /// An invitation, however many occurrences, calendars or accounts it is in.
    public static func key(of e: CalendarEvent) -> String { e.externalID ?? e.id }

    /// The invitations that a sync round brought, by iCalUID. New is only what Google sent as a change since the last round and what
    /// was not here in any form. A full read (the first sync, a new account or calendar, an expired token, the read every 90 days)
    /// cannot tell new from old: it has none.
    public static func added(from old: GoogleCalendarSync?, to new: GoogleCalendarSync) -> Set<String> {
        guard let old, old.syncToken != nil, old.fullSyncs == new.fullSyncs else { return [] }
        let fresh = new.items.filter { gid, g in
            old.items[gid] == nil && g.organizer?.isSelf != true && g.attendees?.contains { $0.isSelf == true && GoogleMapping.status($0.responseStatus) == .needsAction } == true
        }.values
        guard !fresh.isEmpty else { return [] }
        // a moved or longer series has new occurrences, but is no new invitation
        let known = Set(old.items.values.compactMap(\.iCalUID).map(whole)), series = Set(old.items.values.compactMap(\.recurringEventId).map(whole))
        return Set(fresh.filter { !($0.recurringEventId.map { series.contains(whole($0)) } ?? false) }.compactMap(\.iCalUID).filter { !known.contains(whole($0)) })
    }

    /// "This and following" makes a second series: Google writes "_R20261005T090000" into its ids. This is the id of the first one.
    private static func whole(_ id: String) -> String { id.replacing(/_R\d{8}(T\d{6}Z?)?/, with: "") }

    /// When a new invitation came, and into which calendar: a copy in another account may be older, and is not the one to answer.
    public struct Arrival: Sendable, Equatable {
        public var at: Date, calendarID: String
        public init(at: Date, calendarID: String) { self.at = at; self.calendarID = calendarID }
    }

    /// The notifications on screen at `now`. `open`: what still waits for my answer. `arrived`: the new ones, by `key(of:)`.
    /// One goes away by itself like a plain reminder; what came while nobody could see it (`away`) counts from the return.
    public static func active(open: [CalendarEvent], arrived: [String: Arrival], now: Date, away: DateInterval? = nil) -> [MeetingAlert] {
        var left = arrived
        return open.compactMap { e in
            let k = key(of: e)
            guard let a = left[k], a.calendarID == e.calendarID, seen(a, away: away) <= now, now < until(a, away: away) else { return nil }
            left[k] = nil
            return MeetingAlert(id: "invitation:" + k, event: e, call: nil, firedAt: seen(a, away: away), canJoin: false, isInvitation: true)
        }
    }

    /// When its notification goes away.
    public static func until(_ a: Arrival, away: DateInterval?) -> Date { seen(a, away: away).addingTimeInterval(MeetingAlerts.keepAfter) }

    private static func seen(_ a: Arrival, away: DateInterval?) -> Date { away.map { $0.start <= a.at && a.at < $0.end ? $0.end : a.at } ?? a.at }
}
