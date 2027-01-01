import CryptoKit
import Foundation

/// Google Calendar JSON to `CalendarEvent` and back (v4 Phase 8b). Pure: the store passes the ids, the calendar's default reminders and
/// the zone that all-day dates are read in (the app's calendar zone, so an all-day event starts at that day's midnight on the grid).
public enum GoogleMapping {
    /// The conferencing value of "Google Meet" before Google made the link: a store that can make Meet links sends a
    /// `conferenceData.createRequest` instead (and the server's link replaces this one).
    public static let newMeetLink = "https://meet.google.com/new"

    // MARK: Read

    /// Nil for a cancelled event (incremental syncs report deletions that way), for one without a start, and for a working location
    /// ("Home", "Office" on each day: Google shows it as a mark, not as an event).
    public static func event(_ g: GEvent, id: String, calendarID: String, defaultReminders: [Int] = [], zone: TimeZone, seriesPrefix: String = "") -> CalendarEvent? {
        guard g.status != "cancelled", g.eventType != "workingLocation", let s = g.start, let e = g.end else { return nil }
        let allDay = s.date != nil
        guard let start = date(s, zone: zone), let end = date(e, zone: zone) else { return nil }
        // rooms and other resources are not guests (the store keeps their raw entries and sends them back on a guest-list PATCH)
        var attendees = (g.attendees ?? []).filter { $0.resource != true }.map(attendee)
        // the organizer, from `organizer` when the guest list does not mark (or list) them
        if let o = g.organizer, let mail = o.email, !mail.isEmpty, !attendees.isEmpty {
            if let i = attendees.firstIndex(where: { $0.email.lowercased() == mail.lowercased() }) {
                attendees[i].isOrganizer = true
                if o.isSelf == true { attendees[i].isMe = true }
            } else {
                attendees.insert(Attendee(email: mail, name: o.displayName, isOrganizer: true, isMe: o.isSelf ?? false, status: .confirmed), at: 0)
            }
        }
        let me = attendees.first { $0.isMe }
        // My own events without guests: I organise them, no reply to give.
        let status: ResponseStatus = me?.status ?? .confirmed
        let series = g.recurringEventId ?? (g.recurrence != nil ? g.id : nil)
        var ev = CalendarEvent(
            id: id, seriesID: series.map { seriesPrefix + $0 }, calendarID: calendarID, title: g.summary ?? "",
            start: start, end: max(end, start), isAllDay: allDay, status: status, location: g.location ?? "", notes: g.description ?? "",
            recurrence: RRule.recurrence(g.recurrence ?? []),
            attendees: attendees, conferencing: conferencing(g), reminders: reminders(g.reminders, defaults: defaultReminders),
            availability: g.transparency == "transparent" ? .free : .busy,
            visibility: g.visibility == "public" ? .public : (g.visibility == "private" || g.visibility == "confidential") ? .private : .standard,
            timeZoneID: s.timeZone ?? zone.identifier,
            colorHex: g.colorId.flatMap(GoogleColors.hex(colorId:)))
        ev.externalID = g.iCalUID
        ev.webLink = g.htmlLink.flatMap(URL.init(string:))
        return ev
    }

    /// Where a call link that is not a new Meet goes: Google ignores `conferenceData` without a `createRequest` from a client that is
    /// not a conferencing add-on, so a plain link (Zoom, Teams, a pasted Meet link) is kept in the location when that is empty, else
    /// at the end of the description. The call row finds it there (`CallLink` reads the notes and the location).
    public static func placedLink(_ e: CalendarEvent) -> (location: String, notes: String) {
        let link = e.conferencing.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !link.isEmpty, link != newMeetLink, !e.location.contains(link), !e.notes.contains(link) else { return (e.location, e.notes) }
        if e.location.trimmingCharacters(in: .whitespaces).isEmpty { return (link, e.notes) }
        return (e.location, e.notes.isEmpty ? link : e.notes + "\n\n" + link)
    }

    public static func attendee(_ a: GAttendee) -> Attendee {
        let n = a.displayName?.trimmingCharacters(in: .whitespaces)
        return Attendee(email: a.email ?? "", name: (n?.isEmpty ?? true) ? nil : n, isOrganizer: a.organizer ?? false, isMe: a.isSelf ?? false,
                        isOptional: a.optional ?? false, status: status(a.responseStatus))
    }

    public static func status(_ s: String?) -> ResponseStatus {
        switch s {
        case "accepted": .confirmed
        case "tentative": .tentative
        case "declined": .declined
        default: .needsAction
        }
    }

    public static func responseStatus(_ s: ResponseStatus) -> String {
        switch s {
        case .confirmed: "accepted"
        case .tentative: "tentative"
        case .declined: "declined"
        case .needsAction: "needsAction"
        }
    }

    /// The video entry point (Meet, or a third-party add-on's), else the legacy `hangoutLink`.
    public static func conferencing(_ g: GEvent) -> String {
        if let v = g.conferenceData?.entryPoints?.first(where: { $0.entryPointType == "video" })?.uri { return v }
        return g.hangoutLink ?? ""
    }

    /// `useDefault` takes the calendar's default reminders; otherwise the popup overrides (minutes before the start).
    /// An email reminder is not a reminder in Horion: Google sends a mail for it, so it shows no notification (`keptReminders`).
    public static func reminders(_ r: GReminders?, defaults: [Int]) -> [Int] {
        guard let r else { return defaults }
        if r.useDefault == true { return defaults }
        return popupMinutes(r.overrides ?? [])
    }

    /// Google keeps at most this many reminders on an event, the email ones included.
    public static let maxReminders = 5

    /// The minutes of the popup reminders in a list (a reminder without a method is a popup).
    public static func popupMinutes(_ list: [GReminder]) -> [Int] { list.filter { ($0.method ?? "popup") == "popup" }.map(\.minutes) }

    /// The email reminders that Google has for an event (`defaults`: the calendar's, for `useDefault`). A save that changes the
    /// reminders sends them back with the popup ones, so they stay as they are.
    public static func keptReminders(_ r: GReminders?, defaults: [GReminder]) -> [GReminder] {
        let list = r == nil || r?.useDefault == true ? defaults : r?.overrides ?? []
        return list.filter { ($0.method ?? "popup") != "popup" }
    }

    /// `g` with `kept` as its email reminders, when it changes the reminders: a series change keeps the main event's email reminders,
    /// not those of the opened occurrence.
    public static func keeping(_ kept: [GReminder], in g: GEvent) -> GEvent {
        guard let r = g.reminders else { return g }
        var g = g
        g.reminders?.overrides = (r.overrides ?? []).filter { ($0.method ?? "popup") == "popup" } + kept
        return g
    }

    public static func date(_ d: GDateTime, zone: TimeZone) -> Date? {
        if let s = d.dateTime { return RFC3339.date(s) }
        if let s = d.date { return RFC3339.day(s, zone: zone) }
        return nil
    }

    // MARK: Write

    /// The whole event as an insert body. `meetRequestID`: ask Google for a new Meet link (send with `conferenceDataVersion=1`).
    /// `defaults`: the calendar's own reminders. An event that has just these follows the calendar (`useDefault`), email ones included.
    public static func body(_ e: CalendarEvent, zone: TimeZone, meetRequestID: String? = nil, defaults: [GReminder]? = nil) -> GEvent {
        var g = GEvent()
        let placed = placedLink(e)
        g.summary = e.title; g.description = placed.notes; g.location = placed.location
        (g.start, g.end) = times(e, zone: zone)
        if !e.attendees.isEmpty { g.attendees = e.attendees.filter { !$0.email.isEmpty }.map(gAttendee) }
        let own = defaults.map { Set(popupMinutes($0)) } != Set(e.reminders)
        g.reminders = own ? GReminders(useDefault: false, overrides: e.reminders.map { GReminder(minutes: $0) }) : GReminders(useDefault: true)
        g.colorId = e.colorHex.flatMap(GoogleColors.colorId(hex:))
        g.transparency = e.availability == .free ? "transparent" : "opaque"
        g.visibility = switch e.visibility { case .standard: "default"; case .public: "public"; case .private: "private" }
        if let id = meetRequestID { g.conferenceData = GConferenceData(createRequest: GCreateRequest(requestId: id, conferenceSolutionKey: GSolutionKey(type: "hangoutsMeet"))) }
        if let r = e.recurrence { g.recurrence = RRule.lines(r, zone: zone) }
        return g
    }

    /// A PATCH body with only what changed between two versions of an event, or nil when nothing Google stores changed.
    /// My reply is not in it: that is `rsvp` (a patch of my own attendee entry only).
    /// `resources`: the event's raw room and resource entries, sent back with a changed guest list so the room stays booked.
    /// `kept`: the event's email reminders (`keptReminders`), sent back with changed reminders.
    public static func patch(old: CalendarEvent, new: CalendarEvent, zone: TimeZone, meetRequestID: String? = nil, resources: [GAttendee] = [],
                             kept: [GReminder] = []) -> GEvent? {
        var g = GEvent()
        var any = false
        func set<T: Equatable>(_ a: T, _ b: T, _ apply: () -> Void) { if a != b { apply(); any = true } }
        // a new plain call link lands in the location or the notes (`placedLink`)
        let placed: (location: String, notes: String) = old.conferencing != new.conferencing ? placedLink(new) : (new.location, new.notes)
        set(old.title, new.title) { g.summary = new.title }
        set(old.notes, placed.notes) { g.description = placed.notes }
        set(old.location, placed.location) { g.location = placed.location }
        // a new time zone goes with the times (`start.timeZone`, `end.timeZone`)
        if old.start != new.start || old.end != new.end || old.isAllDay != new.isAllDay || (!new.isAllDay && old.timeZoneID != new.timeZoneID) {
            (g.start, g.end) = times(new, zone: zone); any = true
        }
        let guests = { (e: CalendarEvent) in e.attendees.map { [$0.email.lowercased(), $0.name ?? "", "\($0.isOptional)"] } }
        if guests(old) != guests(new) {
            // my own entry keeps my reply as it is stored: the reply goes through `rsvp`
            g.attendees = new.attendees.filter { !$0.email.isEmpty }.map { a in
                var x = gAttendee(a)
                if a.isMe { x.responseStatus = responseStatus(old.status) }
                return x
            } + resources.filter { $0.resource == true }
            any = true
        }
        // the rule goes to the series' main event (the store sends a rule change for the whole series); an empty list ends repeating.
        // The series' skipped dates stay.
        set(old.recurrence, new.recurrence) {
            g.recurrence = new.recurrence.map { r in var r = r; r.dates = old.recurrence?.dates ?? []; return RRule.lines(r, zone: zone) } ?? []
        }
        set(old.reminders, new.reminders) { g.reminders = GReminders(useDefault: false, overrides: new.reminders.map { GReminder(minutes: $0) } + kept) }
        set(old.colorHex, new.colorHex) { g.colorId = new.colorHex.flatMap(GoogleColors.colorId(hex:)) ?? "" }
        set(old.availability, new.availability) { g.transparency = new.availability == .free ? "transparent" : "opaque" }
        set(old.visibility, new.visibility) { g.visibility = switch new.visibility { case .standard: "default"; case .public: "public"; case .private: "private" } }
        // only a new Meet goes in `conferenceData` (with `conferenceDataVersion=1`); removing Google's own Meet is not sent
        if let id = meetRequestID {
            g.conferenceData = GConferenceData(createRequest: GCreateRequest(requestId: id, conferenceSolutionKey: GSolutionKey(type: "hangoutsMeet"))); any = true
        }
        return any ? g : nil
    }

    /// "This and following": a new series from the changed occurrence on, made from the series' main event `m` with `change` (a
    /// `patch` body) on top. The old series is ended before it (`RRule.ended`). `past`: the occurrences before this one, which a
    /// rule that ends after a number of times (COUNT) no longer repeats.
    public static func following(_ m: GEvent, change: GEvent, start: GDateTime, end: GDateTime, past: Int = 0) -> GEvent {
        var g = GEvent(summary: change.summary ?? m.summary, description: change.description ?? m.description, location: change.location ?? m.location,
                       start: start, end: end, attendees: change.attendees ?? m.attendees, reminders: change.reminders ?? m.reminders,
                       colorId: change.colorId ?? m.colorId, recurrence: change.recurrence ?? m.recurrence.map { RRule.counted($0, minus: past) },
                       transparency: change.transparency ?? m.transparency, visibility: change.visibility ?? m.visibility, guestsCanModify: m.guestsCanModify)
        g.conferenceData = change.conferenceData ?? m.conferenceData
        g.guestsCanInviteOthers = m.guestsCanInviteOthers; g.guestsCanSeeOtherGuests = m.guestsCanSeeOtherGuests; g.attachments = m.attachments
        return g
    }

    /// A PATCH that makes the event `there` what an insert body says; nil when it is that already.
    public static func change(from there: GEvent, to body: GEvent) -> GEvent? {
        let utc = TimeZone(identifier: "UTC")!
        func event(_ g: GEvent) -> CalendarEvent? { var g = g; g.status = "confirmed"; return self.event(g, id: "", calendarID: "", zone: utc) }
        guard let old = event(there), var new = event(body) else { return body }
        let replies = Dictionary(old.attendees.map { ($0.email.lowercased(), $0.status) }, uniquingKeysWith: { a, _ in a })
        for i in new.attendees.indices { new.attendees[i].status = replies[new.attendees[i].email.lowercased()] ?? new.attendees[i].status }
        // Google lists the organizer, a body need not
        for a in old.attendees where a.isMe || a.isOrganizer { if !new.attendees.isEmpty || old.attendees.count == 1, !new.attendees.contains(where: { $0.email.lowercased() == a.email.lowercased() }) { new.attendees.append(a) } }
        new.attendees.sort { a, b in (old.attendees.firstIndex { $0.email == a.email } ?? .max) < (old.attendees.firstIndex { $0.email == b.email } ?? .max) }
        let meet = body.conferenceData?.createRequest?.requestId
        new.conferencing = meet != nil && old.conferencing.isEmpty ? newMeetLink : old.conferencing
        new.externalID = old.externalID
        let change = patch(old: old, new: new, zone: utc, meetRequestID: new.conferencing == newMeetLink ? meet : nil)
        return change ?? (there.status == "cancelled" ? GEvent() : nil)
    }

    /// The id of a new event at Google (digits and a to v): always the same one for a draft, or for a text like "series/day".
    public static func newID(_ name: String) -> String {
        if let u = UUID(uuidString: name) ?? (name.isEmpty ? UUID() : nil) { return u.uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
        return SHA256.hash(data: Data(name.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// The series `m` after one occurrence was moved: its first event's times, and its lines when they changed. `following`: the
    /// series goes on from the moved occurrence. `newRule`: the change has a rule of its own.
    public static func moved(_ m: GEvent, by s: SeriesShift, following: Bool, newRule: Bool) throws -> (event: CalendarEvent, lines: [String]?)? {
        guard let first = m.start.flatMap({ date($0, zone: s.math.timeZone) }) else { return nil }
        var e = s.new
        let zone = TimeZone(identifier: m.start?.timeZone ?? e.timeZoneID) ?? s.math.timeZone, lines = newRule ? [] : m.recurrence ?? []
        let r = try s.moved(first: following ? nil : first, last: m.end.flatMap { date($0, zone: s.math.timeZone) }, allDay: m.start?.date != nil, zone: zone, rules: lines)
        (e.start, e.end) = (r.start, r.end)
        return (e, r.rules == lines ? nil : r.rules + (r.skip.isEmpty ? [] : [s.exdate(r.skip)]))
    }

    /// The instant that splits a series before the occurrence `e`: its start, or for an all-day event the midnight of its day in the
    /// calendar's zone (Google compares all-day dates there; the app reads them at its own zone's midnight).
    public static func cutoff(_ e: CalendarEvent, appZone: TimeZone, calendarZone: TimeZone) -> Date {
        e.isAllDay ? RFC3339.day(RFC3339.dayString(e.start, zone: appZone), zone: calendarZone) ?? e.start : e.start
    }

    /// The guest list of a held change: Google's list now (`now`) with what I added, removed and changed since `base`. Nil: I changed
    /// none of it.
    public static func mergedGuests(base: CalendarEvent, edited: CalendarEvent, now: CalendarEvent) -> [Attendee]? {
        let key = { (a: Attendee) in a.email.lowercased() }
        let guests = { (e: CalendarEvent) in e.attendees.map { [key($0), $0.name ?? "", "\($0.isOptional)"] } }
        guard guests(base) != guests(edited) else { return nil }
        let before = Dictionary(base.attendees.map { (key($0), $0) }, uniquingKeysWith: { a, _ in a })
        let mine = Set(edited.attendees.map(key))
        var list = now.attendees.filter { mine.contains(key($0)) || before[key($0)] == nil }
        for a in edited.attendees {
            if let i = list.firstIndex(where: { key($0) == key(a) }) {
                if let b = before[key(a)], b.name != a.name || b.isOptional != a.isOptional { list[i].name = a.name; list[i].isOptional = a.isOptional }
            } else if before[key(a)] == nil {
                list.append(a)
            }
        }
        return list
    }

    /// My reply: a PATCH with my own attendee entry only (`attendeesOmitted`), so the rest of the guest list stays as Google has it.
    public static func rsvp(selfEmail: String, status: ResponseStatus) -> GEvent {
        GEvent(attendees: [GAttendee(email: selfEmail, responseStatus: responseStatus(status))], attendeesOmitted: true)
    }

    /// True when the only difference is my reply.
    public static func onlyReplyChanged(old: CalendarEvent, new: CalendarEvent) -> Bool {
        guard old.status != new.status else { return false }
        var o = old
        o.status = new.status
        return o == new
    }

    static func gAttendee(_ a: Attendee) -> GAttendee {
        GAttendee(email: a.email, displayName: a.name, organizer: a.isOrganizer ? true : nil, isSelf: nil, optional: a.isOptional ? true : nil,
                  responseStatus: responseStatus(a.status))
    }

    public static func times(_ e: CalendarEvent, zone: TimeZone) -> (GDateTime, GDateTime) {
        if e.isAllDay { return (GDateTime(date: RFC3339.dayString(e.start, zone: zone)), GDateTime(date: RFC3339.dayString(e.end, zone: zone))) }
        let tz = TimeZone(identifier: e.timeZoneID) ?? zone
        return (GDateTime(dateTime: RFC3339.string(e.start, zone: tz), timeZone: tz.identifier), GDateTime(dateTime: RFC3339.string(e.end, zone: tz), timeZone: tz.identifier))
    }
}

/// Google's 11 event colours (`colorId` 1...11) as the app's swatches (`EventColors.google`). Google's "Basil" is the swatch "Mint".
public enum GoogleColors {
    public static let names: [String: String] = [
        "1": "Lavender", "2": "Sage", "3": "Grape", "4": "Flamingo", "5": "Banana", "6": "Tangerine",
        "7": "Peacock", "8": "Graphite", "9": "Blueberry", "10": "Mint", "11": "Tomato",
    ]
    public static func hex(colorId: String) -> String? {
        names[colorId].flatMap { n in EventColors.google.first { $0.name == n }?.hex }
    }
    public static func colorId(hex: String) -> String? {
        guard let n = EventColors.google.first(where: { $0.hex.caseInsensitiveCompare(hex) == .orderedSame })?.name else { return nil }
        return names.first { $0.value == n }?.key
    }
}

/// RFC 3339 times ("2026-10-04T19:00:00+02:00", "...Z", with or without fractions) and all-day dates ("2026-10-04").
public enum RFC3339 {
    public static func date(_ s: String) -> Date? {
        // a formatter costs about 0.1 ms, and a sync has thousands of dates
        if let d = plain(s) { return d }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: s)
    }

    /// What Google sends: "2026-10-04T15:10:00+02:00" or "...Z". Nil for anything else.
    public static func plain(_ s: String) -> Date? {
        let b = Array(s.utf8)
        guard b.count == 20 && b[19] == UInt8(ascii: "Z") || b.count == 25 && b[22] == UInt8(ascii: ":"),
              b[4] == UInt8(ascii: "-"), b[7] == UInt8(ascii: "-"), b[10] == UInt8(ascii: "T"), b[13] == UInt8(ascii: ":"), b[16] == UInt8(ascii: ":") else { return nil }
        var ok = true
        func n(_ from: Int, _ count: Int = 2) -> Int {
            b[from..<from + count].reduce(0) { v, c in
                if c < 48 || c > 57 { ok = false }
                return v * 10 + Int(c) - 48
            }
        }
        let year = n(0, 4), month = n(5), day = n(8), hour = n(11), minute = n(14), second = n(17)
        var offset = 0
        if b.count == 25 {
            guard b[19] == UInt8(ascii: "+") || b[19] == UInt8(ascii: "-") else { return nil }
            offset = (n(20) * 60 + n(23)) * (b[19] == UInt8(ascii: "+") ? 60 : -60)
        }
        guard ok, year >= 1600, 1...12 ~= month, 1...28 ~= day || 1...31 ~= day && day <= [31, year % 4 == 0 && (year % 100 != 0 || year % 400 == 0) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1],
              hour < 24, minute < 60, second < 60 else { return nil }
        // the days since 1970, in years that begin in March (so a leap day is the last day)
        let y = month > 2 ? year : year - 1, m = (month + 9) % 12
        let days = 365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + day - 1 - 719_468
        return Date(timeIntervalSince1970: Double(days * 86400 + hour * 3600 + minute * 60 + second - offset))
    }

    public static func string(_ d: Date, zone: TimeZone) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        f.timeZone = zone
        return f.string(from: d)
    }

    /// Midnight of that day in `zone`.
    public static func day(_ s: String, zone: TimeZone) -> Date? {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))
    }

    public static func dayString(_ d: Date, zone: TimeZone) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = zone
        let c = cal.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
}

/// The RRULE subset the editor shows: FREQ, INTERVAL, BYDAY (plain weekdays of a weekly rule), UNTIL. Any other rule keeps its
/// text (`Recurrence.original`): it is shown read-only and written back as it is.
public enum RRule {
    public static let days = ["SU", "MO", "TU", "WE", "TH", "FR", "SA"]

    /// A series' lines (RRULE, EXDATE, RDATE): the first rule, with a second rule and the dates kept as they are.
    public static func recurrence(_ lines: [String]) -> Recurrence? {
        let rules = lines.filter { $0.hasPrefix("RRULE:") }
        guard var r = rules.lazy.compactMap(parse).first else { return nil }
        if rules.count > 1 { r.original = rules }
        r.dates = lines.filter { !$0.hasPrefix("RRULE:") }
        return r
    }

    /// The lines a rule is written as: the calendar's own text when the fields cannot hold it, then the series' dates.
    public static func lines(_ r: Recurrence, zone: TimeZone) -> [String] {
        (r.isHeld ? [format(r, zone: zone)] : r.original) + r.dates
    }

    /// "RRULE:FREQ=WEEKLY;BYDAY=MO" in its parts.
    public static func parts(_ line: String) -> [(key: String, value: String)] {
        line.dropFirst(6).split(separator: ";").compactMap { part in
            let p = part.split(separator: "=", maxSplits: 1).map(String.init)
            return p.count == 2 ? (p[0], p[1]) : nil
        }
    }

    static func until(_ u: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = u.count > 8 ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd"
        return f.date(from: u)
    }

    public static func parse(_ line: String) -> Recurrence? {
        guard line.hasPrefix("RRULE:") else { return nil }
        let kv = Dictionary(parts(line).map { ($0.key, $0.value) }, uniquingKeysWith: { $1 })
        guard let f = kv["FREQ"].flatMap({ Recurrence.Frequency(rawValue: $0.lowercased()) }) else { return nil }
        let weekdays = (kv["BYDAY"] ?? "").split(separator: ",").compactMap { d in days.firstIndex(of: String(d.suffix(2))).map { $0 + 1 } }
        let until = kv["UNTIL"].flatMap(until)
        var r = Recurrence(frequency: f, interval: Int(kv["INTERVAL"] ?? "") ?? 1, weekdays: weekdays, until: until)
        // what the fields cannot hold: other parts, "1MO" or "-1FR", weekdays of a rule that is not weekly, a week start that counts
        let byday = (kv["BYDAY"] ?? "").split(separator: ",")
        let held = Set(kv.keys).isSubset(of: ["FREQ", "INTERVAL", "BYDAY", "UNTIL", "WKST"])
            && (kv["INTERVAL"] == nil || Int(kv["INTERVAL"]!).map { $0 >= 1 } == true) && (kv["UNTIL"] == nil || until != nil)
            && (byday.isEmpty || (f == .weekly && byday.allSatisfy { days.contains(String($0)) }))
            && (kv["WKST"] == nil || kv["WKST"] == "MO" || f != .weekly || r.interval == 1)
        if !held { r.original = [line] }
        return r
    }

    /// A series' RRULE lines ending at `until` (the second before an occurrence: it and the following ones are gone). The other
    /// parts of a rule and the other lines stay; a COUNT gives way to the end.
    public static func ended(_ lines: [String], until: Date) -> [String] {
        lines.map { line in
            guard parse(line) != nil else { return line }
            let kept = line.dropFirst(6).split(separator: ";").map(String.init).filter { !$0.hasPrefix("UNTIL=") && !$0.hasPrefix("COUNT=") }
            return "RRULE:" + (kept + ["UNTIL=" + stamp(until)]).joined(separator: ";")
        }
    }

    /// A series' lines for the series that goes on after `n` of its occurrences: a COUNT is `n` less (at least 1).
    public static func counted(_ lines: [String], minus n: Int) -> [String] {
        guard n > 0 else { return lines }
        return lines.map { line in
            guard line.hasPrefix("RRULE:") else { return line }
            return "RRULE:" + line.dropFirst(6).split(separator: ";").map { p in
                guard p.hasPrefix("COUNT="), let c = Int(p.dropFirst(6)) else { return String(p) }
                return "COUNT=\(max(1, c - n))"
            }.joined(separator: ";")
        }
    }

    /// True when a rule of the series ends after a number of times.
    public static func hasCount(_ lines: [String]) -> Bool {
        lines.contains { $0.hasPrefix("RRULE:") && $0.dropFirst(6).split(separator: ";").contains { $0.hasPrefix("COUNT=") } }
    }

    /// How many of a series' instances (`events.instances`, with the deleted ones) had their place before `cut`. A moved
    /// instance counts by its place in the series, not by where it was moved to.
    public static func instances(_ items: [GEvent], before cut: Date, zone: TimeZone) -> Int {
        items.filter { g in (g.originalStartTime ?? g.start).flatMap { GoogleMapping.date($0, zone: zone) }.map { $0 < cut } ?? false }.count
    }

    /// How many places of a series' rule lie before `cut`, from Google's count of the occurrences before it: an added date (RDATE)
    /// is not a place of the rule, a skipped one (EXDATE) is (Google does not list it).
    public static func positions(instances: Int, lines: [String], before cut: Date, zone: TimeZone) -> Int {
        let n = { (name: String) in dates(lines, name, zone: zone).filter { $0 < cut }.count }
        return max(0, instances - n("RDATE") + n("EXDATE"))
    }

    /// The dates of a series' RDATE or EXDATE lines ("EXDATE;TZID=Europe/Berlin:20261012T100000,20261019T100000", "RDATE:...Z",
    /// "EXDATE;VALUE=DATE:20261012"). Values without a zone are in `zone`.
    public static func dates(_ lines: [String], _ name: String, zone: TimeZone) -> [Date] {
        lines.flatMap { line -> [Date] in
            guard line.hasPrefix(name + ":") || line.hasPrefix(name + ";"), let colon = line.firstIndex(of: ":") else { return [] }
            let tz = line[..<colon].split(separator: ";").first { $0.hasPrefix("TZID=") }.flatMap { TimeZone(identifier: String($0.dropFirst(5))) } ?? zone
            // a PERIOD value ("20270101T150000Z/PT1H") counts by its start
            return line[line.index(after: colon)...].split(separator: ",").compactMap { $0.split(separator: "/").first }.compactMap { v in
                let f = DateFormatter()
                f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = v.hasSuffix("Z") ? TimeZone(identifier: "UTC") : tz
                f.dateFormat = v.count == 8 ? "yyyyMMdd" : v.hasSuffix("Z") ? "yyyyMMdd'T'HHmmss'Z'" : "yyyyMMdd'T'HHmmss"
                return f.date(from: String(v))
            }
        }
    }

    public static func stamp(_ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "UTC"); f.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return f.string(from: d)
    }

    public static func format(_ r: Recurrence, zone: TimeZone) -> String {
        var parts = ["FREQ=\(r.frequency.rawValue.uppercased())"]
        if r.interval > 1 { parts.append("INTERVAL=\(r.interval)") }
        if !r.weekdays.isEmpty { parts.append("BYDAY=" + r.weekdays.compactMap { (1...7).contains($0) ? days[$0 - 1] : nil }.joined(separator: ",")) }
        if let u = r.until { parts.append("UNTIL=" + stamp(u)) }
        return "RRULE:" + parts.joined(separator: ";")
    }
}
