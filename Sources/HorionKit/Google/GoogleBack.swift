import Foundation

extension GoogleMapping {
    /// The id of the second series that "This and following" makes.
    public static func splitID(_ master: String, at cut: Date) -> String { newID("\(master)/\(RRule.stamp(cut))") }

    /// What to send so that `now` becomes `old` again. Nil: nothing differs. A field that was empty is written as empty, as a patch
    /// keeps what it does not name. Replies stay as they are now. What only the organizer may change is left out for others.
    public static func back(to old: GEvent, from now: GEvent) -> GEvent? {
        func text(_ field: KeyPath<GEvent, String?>, empty: String = "") -> String? { old[keyPath: field] == now[keyPath: field] ? nil : old[keyPath: field] ?? empty }
        var p = GEvent(colorId: text(\.colorId), transparency: text(\.transparency, empty: "opaque"), visibility: text(\.visibility, empty: "default"))
        if old.reminders != now.reminders { p.reminders = GReminders(useDefault: old.reminders?.useDefault ?? false, overrides: old.reminders?.overrides ?? []) }
        if old.organizer == nil || old.organizer?.isSelf == true || old.guestsCanModify == true {
            p.status = text(\.status, empty: "confirmed")
            p.summary = text(\.summary); p.description = text(\.description); p.location = text(\.location)
            if old.start != now.start || old.end != now.end { p.start = old.start; p.end = old.end }
            if old.recurrence != now.recurrence { p.recurrence = old.recurrence }
            if old.conferenceData != now.conferenceData { p.conferenceData = old.conferenceData ?? GConferenceData() }
            let replies = Dictionary((now.attendees ?? []).map { ($0.email?.lowercased() ?? "", $0.responseStatus) }, uniquingKeysWith: { a, _ in a })
            let guests = (old.attendees ?? []).map { a in var a = a; if let r = replies[a.email?.lowercased() ?? ""] { a.responseStatus = r }; return a }
            if guests != now.attendees ?? [] { p.attendees = guests }
        }
        return p == GEvent() ? nil : p
    }

    /// The guest list of the series `m` after a change made on one occurrence: the series' own guests and replies, with what was added,
    /// removed and changed there. Somebody who cannot come once, or who comes once only, is not that for every event.
    public static func guests(of m: GEvent, after s: SeriesShift) -> [GAttendee] {
        let key = { (mail: String?) in (mail ?? "").lowercased() }
        let before = Dictionary(s.old.attendees.map { (key($0.email), $0) }, uniquingKeysWith: { a, _ in a })
        let after = Dictionary(s.new.attendees.map { (key($0.email), $0) }, uniquingKeysWith: { a, _ in a })
        var list = (m.attendees ?? []).compactMap { a -> GAttendee? in
            guard a.resource != true, let was = before[key(a.email)] else { return a }
            guard let now = after[key(a.email)] else { return nil }
            var a = a
            if now.name != was.name { a.displayName = now.name }
            if now.isOptional != was.isOptional { a.optional = now.isOptional }
            return a
        }
        let there = Set(list.map { key($0.email) })
        list += s.new.attendees.filter { !$0.email.isEmpty && before[key($0.email)] == nil && !there.contains(key($0.email)) }.map(gAttendee)
        return list
    }
}
