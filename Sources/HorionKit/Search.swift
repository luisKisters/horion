import Foundation

public struct SearchGroup: Identifiable, Sendable {
    public var id: Date { day }
    public var day: Date
    public var events: [CalendarEvent]
}

public enum EventSearch {
    static func fold(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil) }

    /// Every whitespace separated word must appear in title, location, notes or the other guests' names and addresses.
    /// Grouped by day, ascending; more than `limit`: the ones closest to `near`. `texts` keeps its work for the next letter.
    public static func search(_ events: [CalendarEvent], query: String, math: CalendarMath, near: Date? = nil, limit: Int = 200, texts: SearchTexts = SearchTexts()) -> [SearchGroup] {
        let words = query.split(whereSeparator: \.isWhitespace).map { SearchTexts.bytes(String($0)) }
        guard !words.isEmpty else { return [] }
        texts.makeRoom(for: events.count)
        var hits = events.indices.filter { texts.raw(events[$0], has: words) }
        if hits.count > limit {
            let ref = near ?? hits.map { events[$0].start }.min()!
            hits = hits.map { (i: $0, away: abs(events[$0].start.timeIntervalSince(ref))) }.sorted { ($0.away, $0.i) < ($1.away, $1.i) }.map(\.i)
        }
        // the closest first, and no more than are shown: what notes look like without their tags takes time
        return grouped(Array(hits.lazy.map { events[$0] }.filter { texts.visible($0, has: words) }.prefix(limit)), math: math, near: near, limit: limit)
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

/// The words of events, ready to be searched. Kept from one letter to the next: with thousands of events, reading them again each time
/// held the app up for half a second. An event that changed is read again.
public final class SearchTexts {
    private struct Text {
        let title: String, location: String, notes: String, attendees: [Attendee]
        /// As the calendar has it, and as the panel shows it: without the tags of HTML notes and the text Google adds for a Meet.
        /// `shown` is made when it is asked for; nil: not yet.
        let raw: [UInt8]
        var shown: [UInt8]?
    }
    private var texts: [String: Text] = [:]

    public init() {}

    func raw(_ e: CalendarEvent, has words: [[UInt8]]) -> Bool {
        if let t = texts[e.id], t.title == e.title, t.location == e.location, t.notes == e.notes, t.attendees == e.attendees { return Self.has(t.raw, words) }
        let raw = Self.bytes(Self.line(e, notes: e.notes)), plain = !e.notes.contains("<") && !e.notes.contains("-::~")
        texts[e.id] = Text(title: e.title, location: e.location, notes: e.notes, attendees: e.attendees, raw: raw, shown: plain ? raw : nil)
        return Self.has(raw, words)
    }
    /// After `raw`.
    func visible(_ e: CalendarEvent, has words: [[UInt8]]) -> Bool {
        if let shown = texts[e.id]?.shown { return Self.has(shown, words) }
        let shown = Self.bytes(Self.line(e, notes: MeetNotes.visible(e.notes).text))
        texts[e.id]?.shown = shown
        return Self.has(shown, words)
    }
    /// Events that are gone do not stay for good.
    func makeRoom(for n: Int) { if texts.count > 2 * n + 1000 { texts = [:] } }

    private static func line(_ e: CalendarEvent, notes: String) -> String {
        e.title + " " + e.location + " " + notes + " " + e.attendees.filter { !$0.isMe }.map { $0.label + " " + $0.email }.joined(separator: " ")
    }
    /// Without case and accents, in UTF-8.
    static func bytes(_ s: String) -> [UInt8] {
        if s.utf8.allSatisfy({ $0 < 128 }) { return s.utf8.map { $0 >= 65 && $0 <= 90 ? $0 + 32 : $0 } }
        return Array(EventSearch.fold(s).precomposedStringWithCanonicalMapping.utf8)
    }
    private static func has(_ text: [UInt8], _ words: [[UInt8]]) -> Bool {
        text.withUnsafeBytes { t in words.allSatisfy { w in w.withUnsafeBytes { memmem(t.baseAddress!, t.count, $0.baseAddress!, $0.count) != nil } } }
    }
}
