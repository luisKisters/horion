import Foundation

public struct SearchGroup: Identifiable, Sendable {
    public var id: Date { day }
    public var day: Date
    public var events: [CalendarEvent]
}

public enum EventSearch {
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Every whitespace separated word must appear in title, location, notes or the other guests' names and addresses.
    /// Grouped by day, ascending. Upcoming days first when `preferFrom` is set.
    public static func search(_ events: [CalendarEvent], query: String, math: CalendarMath, near: Date? = nil, limit: Int = 200) -> [SearchGroup] {
        let words = fold(query).split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !words.isEmpty else { return [] }
        var hits: [CalendarEvent] = []
        for ev in events {
            func has(_ notes: String) -> Bool {
                let hay = fold(ev.title + " " + ev.location + " " + notes + " " + ev.attendees.filter { !$0.isMe }.map { $0.label + " " + $0.email }.joined(separator: " "))
                return words.allSatisfy { hay.contains($0) }
            }
            // what the panel shows: not the tags of HTML notes, nor the text Google adds for a Meet
            if has(ev.notes), !(ev.notes.contains("<") || ev.notes.contains("-::~")) || has(MeetNotes.visible(ev.notes).text) { hits.append(ev) }
        }
        return grouped(hits, math: math, near: near, limit: limit)
    }

    /// For a search that found nothing: one slip in a word of the title ("stadnup"). Words of three letters or less must be right.
    public static func similar(_ events: [CalendarEvent], query: String, math: CalendarMath, near: Date? = nil, limit: Int = 200) -> [SearchGroup] {
        func split(_ s: String) -> [[Character]] { fold(s).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map(Array.init) }
        let words = split(query)
        guard words.contains(where: { $0.count > 3 }) else { return [] }
        var known: [String: Bool] = [:]        // many events share a title
        let hits = events.filter { e in
            if let k = known[e.title] { return k }
            let there = split(e.title)
            let hit = words.allSatisfy { w in there.contains { w.count > 3 ? isOneSlip(w, $0) : $0.starts(with: w) } }
            known[e.title] = hit
            return hit
        }
        return grouped(hits, math: math, near: near, limit: limit)
    }

    /// `typed` is the start of `word` with at most one letter wrong, missing, too many, or two swapped.
    static func isOneSlip(_ typed: [Character], _ word: [Character]) -> Bool {
        guard let i = typed.indices.first(where: { $0 >= word.count || typed[$0] != word[$0] }) else { return true }
        let rest = typed[(i + 1)...], left = word.dropFirst(i)
        return left.dropFirst().starts(with: rest) || left.starts(with: rest) || left.dropFirst().starts(with: typed[i...])
            || left.count > 1 && i + 1 < typed.count && typed[i] == word[i + 1] && typed[i + 1] == word[i] && left.dropFirst(2).starts(with: rest.dropFirst())
    }

    /// By day, ascending; more than `limit`: the ones closest to `near`.
    private static func grouped(_ found: [CalendarEvent], math: CalendarMath, near: Date?, limit: Int) -> [SearchGroup] {
        var hits = found
        if hits.count > limit {
            let ref = near ?? hits.map(\.start).min() ?? Date()
            hits.sort { abs($0.start.timeIntervalSince(ref)) < abs($1.start.timeIntervalSince(ref)) }
            hits = Array(hits.prefix(limit))
        }
        hits.sort { $0.start < $1.start }

        var groups: [SearchGroup] = []
        for ev in hits {
            let day = math.startOfDay(ev.start)
            if let last = groups.last, last.day == day { groups[groups.count - 1].events.append(ev) } else {
                groups.append(SearchGroup(day: day, events: [ev]))
            }
        }
        return groups
    }

    /// Command menu matches: every word appears in the title or the place. Nearest day to `today` first (a past day just
    /// before the same distance ahead), then by start.
    public static func nearest(_ events: [CalendarEvent], query: String, today: Date, math: CalendarMath, limit: Int) -> [CalendarEvent] {
        let words = fold(query).split(whereSeparator: { $0.isWhitespace })
        guard !words.isEmpty else { return [] }
        let day0 = math.startOfDay(today)
        func distance(_ e: CalendarEvent) -> Double {
            let d = Double(math.daysBetween(day0, math.startOfDay(e.start)))
            return abs(d < 0 ? d + 0.5 : d)
        }
        var seen = Set<String>()
        var hits: [(event: CalendarEvent, distance: Double)] = []
        for e in events {
            let hay = fold(e.title + " " + e.location)
            guard words.allSatisfy({ hay.contains($0) }) else { continue }
            if seen.insert(e.id).inserted { hits.append((e, distance(e))) }
        }
        hits.sort { a, b in a.distance != b.distance ? a.distance < b.distance : a.event.start < b.event.start }
        return hits.prefix(limit).map(\.event)
    }
}
