import Foundation

/// One meeting notification on screen (design/mockup-v23): an event with a call, from its last reminder that has passed.
public struct MeetingAlert: Identifiable, Equatable, Sendable {
    /// `MeetingAlerts.key(of:)`.
    public var id: String
    public var event: CalendarEvent
    public var call: CallLink
    /// The reminder (or the 1 min Join notification) that shows it.
    public var firedAt: Date
    /// From 5 min before the start: the notification has Join.
    public var canJoin: Bool

    public init(id: String, event: CalendarEvent, call: CallLink, firedAt: Date, canJoin: Bool) {
        self.id = id; self.event = event; self.call = call; self.firedAt = firedAt; self.canJoin = canJoin
    }
}

/// The rules of the meeting notifications (design/mockup-v23, DECISIONS.md):
/// - Only events with a call link (`CallLink`) notify. Declined events, all-day events and teammates' events never do.
/// - Each reminder of such an event shows a notification. A notification stays until it is closed, the call is joined,
///   or 10 min after the start (the end, if that is sooner).
/// - From 5 min before the start until 10 min after it, the notification has Join.
/// - With `leadMinute`, a Join notification also comes 1 min before the start when no reminder is 5 min or closer.
public enum MeetingAlerts {
    /// Join shows from this many seconds before the start.
    public static let joinBefore: TimeInterval = 5 * 60
    /// A notification goes away this many seconds after the start.
    public static let keepAfter: TimeInterval = 10 * 60
    /// The extra Join notification, in minutes before the start.
    public static let leadMinutes = 1

    /// The meeting's shared id and its start: each occurrence of a series has its own key, and the same meeting seen through two
    /// accounts (EventKit's CalDAV copy and the Google API) has one.
    public static func key(of e: CalendarEvent) -> String { "\(e.externalID ?? e.id)@\(Int(e.start.timeIntervalSince1970))" }

    public static func call(_ e: CalendarEvent) -> CallLink? {
        guard !e.isAllDay, e.status != .declined, e.ownerEmail == nil else { return nil }
        return CallLink.parse(e)
    }

    /// When the notification goes away by itself.
    public static func expiry(_ e: CalendarEvent) -> Date { min(max(e.end, e.start), e.start.addingTimeInterval(keepAfter)) }

    /// The times a notification shows: each reminder, plus 1 min before the start when no reminder is 5 min or closer.
    public static func fireTimes(_ e: CalendarEvent, leadMinute: Bool) -> [Date] {
        fireTimes(e, reminders: e.reminders, leadMinute: leadMinute)
    }

    private static func fireTimes(_ e: CalendarEvent, reminders: [Int], leadMinute: Bool) -> [Date] {
        var minutes = reminders
        if leadMinute && !minutes.contains(where: { $0 <= Int(joinBefore / 60) }) { minutes.append(leadMinutes) }
        return minutes.map { e.start.addingTimeInterval(-TimeInterval($0) * 60) }.sorted()
    }

    /// The notifications on screen at `now`, the soonest call first.
    /// `closed`: per `key(of:)`, when the notification was closed. A later reminder shows it again; `.distantFuture` never does (joined).
    public static func active(events: [CalendarEvent], now: Date, closed: [String: Date], leadMinute: Bool) -> [MeetingAlert] {
        meetings(events, now: now).compactMap { m in
            guard let fired = fireTimes(m.event, reminders: m.reminders, leadMinute: leadMinute).last(where: { $0 <= now }),
                  (closed[m.key].map { $0 < fired } ?? true) else { return nil }
            return MeetingAlert(id: m.key, event: m.event, call: m.call, firedAt: fired,
                                canJoin: m.event.start.timeIntervalSince(now) <= joinBefore)
        }
    }

    /// The meetings that can notify at `now`, the soonest first. Copies of one meeting (two accounts, `key(of:)`) are one
    /// meeting with the reminders of all copies, so the 1 min Join notification comes only when no copy has one that close.
    /// The event stays the first copy as it is: opening or editing it must not save another copy's reminders.
    private typealias Meeting = (key: String, event: CalendarEvent, call: CallLink, reminders: [Int])
    private static func meetings(_ events: [CalendarEvent], now: Date) -> [Meeting] {
        var out: [Meeting] = []
        var index: [String: Int] = [:]
        for e in events.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) {
            guard let call = call(e), now < expiry(e) else { continue }
            let k = key(of: e)
            if let i = index[k] { out[i].reminders += e.reminders } else { index[k] = out.count; out.append((k, e, call, e.reminders)) }
        }
        return out
    }

    /// True once the meeting of `key(of:)` can no longer notify (10 min after its start): its close or Join record can go.
    public static func isOver(key: String, now: Date) -> Bool {
        guard let s = key.split(separator: "@").last.flatMap({ TimeInterval(String($0)) }) else { return true }
        return now.timeIntervalSince1970 >= s + keepAfter
    }

    /// The next time after `now` at which `active` can change: a reminder, the start of Join, or a notification going away.
    public static func nextChange(events: [CalendarEvent], now: Date, leadMinute: Bool) -> Date? {
        var next: Date?
        func take(_ d: Date) { if d > now, d < (next ?? .distantFuture) { next = d } }
        for m in meetings(events, now: now) {
            fireTimes(m.event, reminders: m.reminders, leadMinute: leadMinute).forEach(take)
            take(m.event.start.addingTimeInterval(-joinBefore))
            take(expiry(m.event))
        }
        return next
    }

    /// "in 3 min", "now", "started 4 min ago" (the countdown on a notification).
    public static func countdown(_ e: CalendarEvent, now: Date) -> String {
        let d = e.start.timeIntervalSince(now)
        if d > 0 {
            let m = Int((d / 60).rounded(.up))
            return m < 60 ? "in \(m) min" : Self.hours(m)
        }
        if d > -60 { return "now" }
        return "started \(Int((-d / 60).rounded(.down))) min ago"
    }

    private static func hours(_ m: Int) -> String {
        if m >= 24 * 60 { let d = (m + 12 * 60) / (24 * 60); return d == 1 ? "in 1 day" : "in \(d) days" }
        let h = m / 60, r = m % 60
        return r == 0 ? "in \(h) h" : "in \(h) h \(r) min"
    }
}
