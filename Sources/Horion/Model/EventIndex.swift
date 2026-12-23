import Foundation
import Observation
import HorionKit

/// Every event that is loaded, by day. Views and keys ask it, never the store.
///
/// The app's store reads EventKit in the background (`readsInBackground`): the index keeps the days around the view loaded, keeps
/// the old days while newer ones load, and says so only when a day really changed. The in-memory stores (demo, tests) are read at
/// once when a day is asked for.
@MainActor @Observable
final class EventIndex {
    private struct Day { var events: [CalendarEvent]; var generation: Int }

    /// Goes up when the store's changes reached the loaded days. Reading a day for the first time in an in-memory store does not count,
    /// so a view may ask in its body.
    private(set) var version = 0
    /// Goes up with every change to `days`: a day's generation, and the key of the caches.
    @ObservationIgnored private var stamp = 0
    /// Loaded events changed by a background read.
    @ObservationIgnored var onChange: (() -> Void)?

    @ObservationIgnored private let store: CalendarStore
    @ObservationIgnored private var math: CalendarMath
    /// By the start of the day.
    @ObservationIgnored private var days: [Date: Day] = [:]
    @ObservationIgnored private var byID: [String: CalendarEvent] = [:]
    /// Loaded days that the store may know newer events for. They stay in use until they are read again.
    @ObservationIgnored private var stale: Set<Date> = []
    @ObservationIgnored private var isReading = false
    /// Counts the store's changes and our own writes: a read that began before one may bring old events.
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var writes = 0

    /// The days on screen, the days "what is next" looks at, and the days a search looks through (nil: no search yet).
    @ObservationIgnored private var view: DateInterval?
    @ObservationIgnored private var today: DateInterval?
    @ObservationIgnored private var searched: DateInterval?
    @ObservationIgnored private var isSearching = false

    /// Days kept loaded on each side of the view, the distance to an unloaded day that starts a read, and how far a day may be
    /// from the view before it is dropped.
    static let ahead = 42, margin = 14, far = 90

    init(store: CalendarStore, math: CalendarMath) { self.store = store; self.math = math }

    // MARK: Asking

    func isLoaded(_ day: Date) -> Bool { _ = version; return days[math.startOfDay(day)] != nil }

    /// Every event that touches this day, by start.
    func events(on day: Date) -> [CalendarEvent] {
        _ = version
        let d = math.startOfDay(day)
        need(DateInterval(start: d, end: after(d)))
        return days[d]?.events ?? []
    }

    /// Every event that touches the range, each once, by start.
    func events(in range: DateInterval) -> [CalendarEvent] {
        _ = version
        need(range)
        var out: [CalendarEvent] = []
        var before = false      // the day before is loaded: what goes on from it is in `out`
        for d in dayStarts(range) {
            for e in days[d]?.events ?? [] where (!before || e.start >= d) && e.touches(range) { out.append(e) }
            before = days[d] != nil
        }
        return out
    }

    func event(id: String) -> CalendarEvent? { _ = version; return byID[id] }

    /// Goes up when this day's events changed.
    func generation(of day: Date) -> Int { _ = version; return days[math.startOfDay(day)]?.generation ?? 0 }

    // MARK: What stays loaded

    /// What is on screen now. Cheap when nothing is missing.
    func show(_ range: DateInterval) {
        guard range != view else { return }
        view = range
        store.shows(range)
        // the first days are read at once: the window opens with its events
        if days.isEmpty { read([range] + [today].compactMap { $0 }) }
        need(pad(range, 7))
        fill()
    }

    /// The days "what is next" looks at.
    func pin(today range: DateInterval) {
        guard range != today else { return }
        today = range
        if store.readsInBackground { fill() }
    }

    /// Everything a search looks through: a year on each side of `date`. What is loaded comes at once, the rest with `onChange`.
    func searchable(around date: Date) -> [CalendarEvent] {
        let day = math.startOfDay(date)
        let range = DateInterval(start: math.addDays(day, -365), end: math.addDays(day, 365))
        searched = range
        isSearching = true
        searchIsLoaded = !store.readsInBackground || runs(range).isEmpty
        fill()
        if let c = corpus, c.stamp == stamp { return c.events }
        let list = events(in: range)
        corpus = (stamp, list)
        return list
    }
    @ObservationIgnored private var corpus: (stamp: Int, events: [CalendarEvent])?

    /// The search has looked through everything: what is not found is not there.
    private(set) var searchIsLoaded = false

    /// The search is closed. Its days stay, but a store change no longer reads them again until the next search.
    func endSearch() { isSearching = false }

    /// The other guests of the loaded events, by name.
    var people: [Teammate] {
        _ = version
        if let p = peopleCache, p.stamp == stamp { return p.list }
        var seen: [String: Teammate] = [:]
        for e in byID.values { for a in e.attendees where !a.isMe && !a.email.isEmpty && seen[a.email] == nil { seen[a.email] = Teammate(name: a.label, email: a.email) } }
        let list = seen.values.sorted { ($0.name.lowercased(), $0.email) < ($1.name.lowercased(), $1.email) }
        peopleCache = (stamp, list)
        return list
    }
    @ObservationIgnored private var peopleCache: (stamp: Int, list: [Teammate])?

    // MARK: Changes

    /// The store changed somewhere: the loaded days are read again in the background and stay in use until then.
    func storeChanged() {
        changes += 1
        stale = Set(days.keys)
        fill()
    }

    /// Our own write: what is on screen, what is next and `near` (the written event's days) are read at once, so the grid never
    /// shows the old state again. The other days follow in the background.
    func written(near: [DateInterval] = []) {
        changes += 1; writes += 1
        if store.readsInBackground { stale = Set(days.keys) } else { replace(days.mapValues { _ in nil }) }
        read([view, today].compactMap { $0 } + near)
        version += 1
        fill()
    }

    /// Another time zone: the days begin at other instants. Another first weekday keeps the days.
    func reset(_ math: CalendarMath) {
        let sameDays = math.timeZone == self.math.timeZone
        self.math = math
        guard !sameDays else { return }
        changes += 1; writes += 1
        days = [:]; byID = [:]; stale = []; view = nil
        version += 1
    }

    // MARK: Reading

    /// In-memory stores: reads the missing days now. A background store's days come with `fill`.
    private func need(_ range: DateInterval) {
        guard !store.readsInBackground else { return }
        let missing = runs(range)
        if !missing.isEmpty { read(missing) }
    }

    private func read(_ ranges: [DateInterval]) { for r in ranges { apply(store.events(in: whole(r)), to: whole(r), changes: changes, writes: writes) } }

    /// Reads what should be loaded and is missing or stale, one piece after the other in the background. What is most urgent is
    /// picked again after each piece, so the view never waits for a whole search.
    private func fill() {
        guard store.readsInBackground, !isReading else { return }
        isReading = true
        Task { @MainActor [weak self] in
            while let self, let r = self.mostUrgent() {
                let (changes, writes, zone) = (self.changes, self.writes, self.math.timeZone)
                let list = await self.store.loadEvents(in: r)
                if zone != self.math.timeZone { continue }      // days of the old zone
                if self.apply(list, to: r, changes: changes, writes: writes) { self.version += 1; self.onChange?() }
            }
            guard let self else { return }
            self.isReading = false
            if self.isSearching && !self.searchIsLoaded { self.searchIsLoaded = true; self.onChange?() }
        }
    }

    private func mostUrgent() -> DateInterval? {
        if let v = view {
            if let r = runs(v).first { return r }
            if !runs(pad(v, Self.margin)).isEmpty { return runs(pad(v, Self.ahead)).first }
        }
        if let today, let r = runs(today).first { return r }
        return isSearching ? searched.flatMap { runs($0).first } : nil
    }

    /// Takes over what a read of whole days brought. Returns whether a day changed.
    @discardableResult
    private func apply(_ list: [CalendarEvent], to range: DateInterval, changes: Int, writes: Int) -> Bool {
        let starts = dayStarts(range)
        var new = [[CalendarEvent]](repeating: [], count: starts.count)
        // by place in the list: an event is a large struct, and copying it around is the real cost of a sort
        let order = list.indices.map { (at: list[$0].start.timeIntervalSinceReferenceDate, i: $0) }.sorted { $0.at != $1.at ? $0.at < $1.at : list[$0.i].id < list[$1.i].id }
        for e in order.lazy.map({ list[$0.i] }) where e.touches(range) {
            var i = max(0, RangeLayoutBuilder.dayIndex(e.start, starts: starts))
            repeat { new[i].append(e); i += 1 } while i < starts.count && starts[i] < e.end
        }
        var changed: [Date: [CalendarEvent]?] = [:]
        for (d, events) in zip(starts, new) {
            // a read from before our own write must not bring the old state back
            if days[d] != nil && writes != self.writes { continue }
            if changes == self.changes { stale.remove(d) } else { stale.insert(d) }
            if days[d]?.events != events { changed[d] = .some(events) }
        }
        replace(changed)
        return !changed.isEmpty
    }

    /// Sets days (nil: drops them) and keeps `byID` in step.
    private func replace(_ changed: [Date: [CalendarEvent]?]) {
        guard !changed.isEmpty else { return }
        stamp += 1
        var gone: [CalendarEvent] = []
        for (d, events) in changed {
            gone += days[d]?.events ?? []
            days[d] = events.map { Day(events: $0, generation: stamp) }
            if events == nil { stale.remove(d) }
        }
        for e in gone { byID[e.id] = nil }
        for case let events? in changed.values { for e in events { byID[e.id] = e } }
        // still there on another day: it goes over several, or it moved and only its old day is read again now
        let lost = Set(gone.map(\.id)).filter { byID[$0] == nil }
        if !lost.isEmpty { for day in days.values { for e in day.events where lost.contains(e.id) { byID[e.id] = e } } }
    }

    /// Lets days go that are far from the view, from today and from a search. Not part of `show`: it takes time that a jump needs.
    func dropFar() {
        guard let v = view else { return }
        let keep = [pad(v, Self.far), today, searched].compactMap { $0 }
        let old = days.keys.filter { d in !keep.contains { $0.start <= d && d < $0.end } }
        guard !old.isEmpty else { return }
        stamp += 1
        // A month of a full calendar has 1500 events: one look at each. Only what goes on past its day can be on a day that stays.
        var longer: [CalendarEvent] = []
        for d in old {
            let next = after(d)
            stale.remove(d)
            for e in days.removeValue(forKey: d)?.events ?? [] {
                // an event that moved is known by its new day
                guard let at = byID.index(forKey: e.id), case let known = byID[at].value, known.start == e.start else { continue }
                byID.remove(at: at)
                if known.start < d || known.end > next { longer.append(known) }
            }
        }
        // as a day that stays has it: the day that goes may not know yet that it was deleted
        for e in longer {
            byID[e.id] = dayStarts(DateInterval(start: e.start, end: max(e.start, e.end))).lazy
                .compactMap { self.days[$0]?.events.first { $0.id == e.id } }.first
        }
    }

    // MARK: Days

    private func whole(_ r: DateInterval) -> DateInterval { let s = dayStarts(r); return DateInterval(start: s[0], end: after(s[s.count - 1])) }
    private func pad(_ r: DateInterval, _ n: Int) -> DateInterval { DateInterval(start: math.addDays(r.start, -n), end: math.addDays(r.end, n)) }
    /// The start of the next day. Where the clock changes at midnight a day starts at 01:00, and the one after it at 00:00 again.
    private func after(_ day: Date) -> Date { math.startOfDay(math.addDays(day, 1)) }

    /// The starts of the days a range touches (at least one).
    private func dayStarts(_ r: DateInterval) -> [Date] {
        var out = [math.startOfDay(r.start)]
        while case let d = after(out[out.count - 1]), d < r.end { out.append(d) }
        return out
    }

    /// The runs of days in `range` that are missing or stale, in pieces of at most 90 days.
    private func runs(_ range: DateInterval) -> [DateInterval] {
        var out: [[Date]] = [], last: Int?
        for (i, d) in dayStarts(range).enumerated() where days[d] == nil || stale.contains(d) {
            if let l = last, l == i - 1, out[out.count - 1].count < 90 { out[out.count - 1].append(d) } else { out.append([d]) }
            last = i
        }
        return out.map { DateInterval(start: $0[0], end: after($0[$0.count - 1])) }
    }
}
