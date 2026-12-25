import Foundation
import HorionKit

/// The events of one Google account as the app sees them, by start.
struct GoogleEvents {
    private(set) var all: [CalendarEvent] = []
    /// The longest event: how far before a range one can begin that still touches it.
    private var longest: TimeInterval = 0
    /// What each Google event was mapped to, by our id: only a changed one is mapped again.
    private var mapped: [String: (from: GEvent, defaults: [Int], event: CalendarEvent)] = [:]
    private var byID: [String: CalendarEvent] = [:]
    /// The iCalUIDs per calendar.
    private(set) var uids: [String: Set<String>] = [:]
    /// Event id to (Google calendar id, Google event id).
    private(set) var refs: [String: (cal: String, gid: String)] = [:]

    static let busyHex = "#B9B9B9"

    subscript(id: String) -> CalendarEvent? { byID[id] }

    func events(in range: DateInterval) -> [CalendarEvent] {
        let first = all.partitionIndex { $0.start >= range.start.addingTimeInterval(-longest) }
        let end = all.partitionIndex { $0.start > range.end }
        return first < end ? all[first..<end].filter { $0.touches(range) } : []
    }

    /// `rules`: by "<calendar>/<main event id>". `over`: our own copies, instead of Google's (nil: deleted here).
    mutating func build(_ calendars: [(GCalendarListEntry, GoogleCalendarSync)], zone: TimeZone, key: (String) -> String, id ourID: (String, String) -> String,
                        rules: [String: Recurrence?], over: [String: CalendarEvent?]) {
        var out: [CalendarEvent] = []
        let before = mapped
        mapped.removeAll(keepingCapacity: true); refs.removeAll(keepingCapacity: true)
        for (c, s) in calendars {
            // the calendar's own list first: it keeps each reminder's method, also in a cache written before email reminders were left out
            let defaults = c.defaultReminders.map(GoogleMapping.popupMinutes) ?? s.defaultReminders
            let key = key(c.id)
            for (gid, g) in s.items {
                let id = ourID(c.id, gid)
                var e: CalendarEvent
                if let m = before[id], m.from == g, m.defaults == defaults, m.event.calendarID == key { e = m.event } else {
                    guard let new = GoogleMapping.event(g, id: id, calendarID: key, defaultReminders: defaults, zone: zone, seriesPrefix: key + "/") else { continue }
                    e = new
                    // someone else's private event: Google tells only that the time is taken
                    if g.summary == nil, !c.isWritable, e.visibility == .private || c.isBusyOnly { e.title = "Busy" }
                    if c.isBusyOnly {
                        // quiet: grey, and nothing reminds me of it. Without its iCalUID it hides no copy that has a title.
                        e.colorHex = Self.busyHex; e.reminders = []; e.externalID = nil
                    }
                }
                mapped[id] = (g, defaults, e)
                if e.recurrence == nil, let sid = g.recurringEventId, let r = rules["\(c.id)/\(sid)"] { e.recurrence = r }
                out.append(e)
                refs[id] = (c.id, gid)
            }
        }
        if !over.isEmpty { out.removeAll { over[$0.id] != nil }; out += over.values.compactMap { $0 } }
        // by place in the list: an event is a large struct, and copying it around is the real cost of a sort
        all = out.indices.map { (at: out[$0].start, i: $0) }.sorted { $0.at != $1.at ? $0.at < $1.at : out[$0.i].id < out[$1.i].id }.map { out[$0.i] }
        longest = all.reduce(0) { max($0, $1.end.timeIntervalSince($1.start)) }
        byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        uids = [:]
        for e in all { if let u = e.externalID { uids[e.calendarID, default: []].insert(u) } }
    }

    /// Our own copy of one event, new or changed.
    mutating func put(_ e: CalendarEvent) {
        let from = byID[e.id]?.calendarID
        all.removeAll { $0.id == e.id }
        all.insert(e, at: all.partitionIndex { $0.start > e.start })
        longest = max(longest, e.end.timeIntervalSince(e.start))
        byID[e.id] = e
        // moved to another calendar: its iCalUID moves along at once (a hidden calendar's UIDs hide no EventKit copies)
        if let from, from != e.calendarID {
            for c in [from, e.calendarID] { uids[c] = Set(all.lazy.filter { $0.calendarID == c }.compactMap(\.externalID)) }
        }
    }

    mutating func remove(_ ids: Set<String>) {
        all.removeAll { ids.contains($0.id) }
        for id in ids { byID[id] = nil }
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
