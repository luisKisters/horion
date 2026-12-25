import Foundation

/// One notification on screen: an event at one of its reminder times. With a call it has Join near the start (design/mockup-v23).
public struct MeetingAlert: Identifiable, Equatable, Sendable {
    /// `MeetingAlerts.key(of:)`.
    public var id: String
    public var event: CalendarEvent
    /// nil: a plain reminder, never with Join.
    public var call: CallLink?
    /// Since when it shows: the reminder (or the 1 min Join notification), or the return to the Mac when it came in between.
    public var firedAt: Date
    /// From 5 min before the start of a call: the notification has Join.
    public var canJoin: Bool
    /// A new invitation (`Invitations.active`): the notification has Yes, Maybe and No.
    public var isInvitation: Bool

    public init(id: String, event: CalendarEvent, call: CallLink?, firedAt: Date, canJoin: Bool, isInvitation: Bool = false) {
        self.id = id; self.event = event; self.call = call; self.firedAt = firedAt; self.canJoin = canJoin; self.isInvitation = isInvitation
    }
}

/// The rules of the notifications (calls: design/mockup-v23, DECISIONS.md):
/// - Each reminder of an event shows a notification. Declined events and teammates' events never do.
/// - It goes away by itself 10 min after it came. The reminder of a call in the last hour before it stays until the call is joined,
///   or 10 min after the start (the end, if that is sooner).
/// - From 5 min before the start until 10 min after it, the notification of a call has Join.
/// - With `leadMinute`, a Join notification also comes 1 min before the start of a call when no reminder is 5 min or closer.
/// - A reminder that came while nobody could see it (`away`: the screen was off, Horion did not run) counts from the return.
/// - The reminder of an all-day event that falls into the night waits until the morning.
public enum MeetingAlerts {
    /// Join shows from this many seconds before the start.
    public static let joinBefore: TimeInterval = 5 * 60
    /// A notification goes away this many seconds after the start; a plain reminder also this many after it came.
    public static let keepAfter: TimeInterval = 10 * 60
    /// The reminder of a call stays from this many seconds before the start.
    public static let callStays: TimeInterval = 60 * 60
    /// The extra Join notification, in minutes before the start.
    public static let leadMinutes = 1
    /// The longest reminder Google takes, in days.
    public static let farthestDays = 28

    /// The meeting's shared id and its start: each occurrence of a series has its own key, and the same meeting seen through two
    /// accounts (EventKit's CalDAV copy and the Google API) has one.
    public static func key(of e: CalendarEvent) -> String { "\(e.externalID ?? e.id)@\(Int(e.start.timeIntervalSince1970))" }

    public static func reminds(_ e: CalendarEvent) -> Bool { e.status != .declined && e.ownerEmail == nil }

    public static func call(_ e: CalendarEvent) -> CallLink? {
        guard !e.isAllDay, reminds(e) else { return nil }
        return CallLink.parse(e)
    }

    /// From here on the event has no notification. An all-day event has its first day.
    static func expiry(_ e: CalendarEvent, isCall: Bool) -> Date {
        if e.isAllDay { return min(e.end, e.start.addingTimeInterval(24 * 3600)) }
        let late = e.start.addingTimeInterval(keepAfter)
        return isCall ? min(max(e.end, e.start), late) : late
    }

    /// The times a notification shows: each reminder, plus 1 min before the start of a call when no reminder is 5 min or closer.
    public static func fireTimes(_ e: CalendarEvent, leadMinute: Bool, calendar: Calendar = .current) -> [Date] {
        fireTimes(e, reminders: e.reminders, leadMinute: leadMinute && call(e) != nil, calendar: calendar)
    }

    private static func fireTimes(_ e: CalendarEvent, reminders: [Int], leadMinute: Bool, calendar: Calendar) -> [Date] {
        var minutes = reminders
        if leadMinute && !minutes.contains(where: { $0 <= Int(joinBefore / 60) }) { minutes.append(leadMinutes) }
        // an hour or less before a whole day is the calendar's default for timed events: Google sends it along, but does not use it
        if e.isAllDay { minutes.removeAll { (1...60).contains($0) } }
        return minutes.map { m in
            let d = e.start.addingTimeInterval(-TimeInterval(m) * 60)
            return e.isAllDay ? afterNight(d, calendar) : d
        }.sorted()
    }

    /// 23:00 to 7:00 becomes 8:00. An all-day event starts at midnight, so "on the day" would ring then.
    private static func afterNight(_ d: Date, _ calendar: Calendar) -> Date {
        let h = calendar.component(.hour, from: d)
        guard h >= 23 || h < 7 else { return d }
        return calendar.nextDate(after: d, matching: DateComponents(hour: 8, minute: 0, second: 0), matchingPolicy: .nextTime) ?? d
    }

    /// The notifications on screen at `now`: the calls to join, then the others, the soonest first.
    /// `closed`: per `key(of:)`, when the notification was closed. A later reminder shows it again; `.distantFuture` never does (joined).
    public static func active(events: [CalendarEvent], now: Date, closed: [String: Date], leadMinute: Bool, away: DateInterval? = nil,
                              calendar: Calendar = .current) -> [MeetingAlert] {
        let all = meetings(events, now: now).compactMap { m -> MeetingAlert? in
            guard let t = times(m, leadMinute: leadMinute, away: away, calendar: calendar).last(where: { $0.from <= now }), now < t.until,
                  (closed[m.key].map { $0 < t.due } ?? true) else { return nil }
            return MeetingAlert(id: m.key, event: m.event, call: m.call, firedAt: t.from,
                                canJoin: m.call != nil && m.event.start.timeIntervalSince(now) <= joinBefore)
        }
        return all.filter(\.canJoin) + all.filter { !$0.canJoin }
    }

    /// When each notification of a meeting is due, comes and goes.
    private static func times(_ m: Meeting, leadMinute: Bool, away: DateInterval?, calendar: Calendar) -> [(due: Date, from: Date, until: Date)] {
        let end = expiry(m.event, isCall: m.call != nil)
        return fireTimes(m.event, reminders: m.reminders, leadMinute: leadMinute && m.call != nil, calendar: calendar).map { f in
            if m.call != nil, m.event.start.timeIntervalSince(f) <= callStays { return (f, f, end) }
            var from = f
            if let away, away.start < f, f < away.end {
                from = m.event.isAllDay && away.end != .distantFuture ? afterNight(away.end, calendar) : away.end
            }
            return (f, from, min(end, from.addingTimeInterval(keepAfter)))
        }
    }

    /// The events that can notify at `now`, the soonest first. Copies of one meeting (two accounts, `key(of:)`) are one
    /// meeting with the reminders of all copies (a copy with the link wins), so the 1 min Join notification comes only when no copy has one that close.
    /// The event stays the first copy as it is: opening or editing it must not save another copy's reminders.
    private typealias Meeting = (key: String, event: CalendarEvent, call: CallLink?, reminders: [Int])
    private static func meetings(_ events: [CalendarEvent], now: Date) -> [Meeting] {
        var out: [Meeting] = []
        var index: [String: Int] = [:]
        for e in events.sorted(by: { ($0.start, $0.id) < ($1.start, $1.id) }) where reminds(e) {
            let call = call(e)
            guard now < expiry(e, isCall: call != nil) else { continue }
            let k = key(of: e)
            if let i = index[k] {
                out[i].reminders += e.reminders
                if out[i].call == nil, let call { out[i].event = e; out[i].call = call }      // the link is in one copy only
            } else { index[k] = out.count; out.append((k, e, call, e.reminders)) }
        }
        return out
    }

    /// True once the event of `key(of:)` can no longer notify (an all-day event can for a day): its close or Join record can go.
    public static func isOver(key: String, now: Date) -> Bool {
        guard let s = key.split(separator: "@").last.flatMap({ TimeInterval(String($0)) }) else { return true }
        return now.timeIntervalSince1970 >= s + 24 * 3600
    }

    /// The next time after `now` at which `active` can change: a reminder, the start of Join, or a notification going away.
    public static func nextChange(events: [CalendarEvent], now: Date, leadMinute: Bool, away: DateInterval? = nil, calendar: Calendar = .current) -> Date? {
        var next: Date?
        func take(_ d: Date) { if d > now, d < (next ?? .distantFuture) { next = d } }
        for m in meetings(events, now: now) {
            for t in times(m, leadMinute: leadMinute, away: away, calendar: calendar) { take(t.from); take(t.until) }
            if m.call != nil { take(m.event.start.addingTimeInterval(-joinBefore)) }
        }
        return next
    }

    /// "in 3 min", "now", "started 4 min ago" (the countdown on a notification); "today", "tomorrow", "in 3 days" for a whole day.
    public static func countdown(_ e: CalendarEvent, now: Date, calendar: Calendar = .current) -> String {
        if e.isAllDay {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: e.start)).day ?? 0
            return days <= 0 ? "today" : days == 1 ? "tomorrow" : "in \(days) days"
        }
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
