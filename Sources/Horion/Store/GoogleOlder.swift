import Foundation
import HorionKit

/// Events from before the synced window. They are read in pieces of 90 days when their time is on screen, and only a few pieces stay
/// in memory. They are never in the cache file or in a sync round, so neither grows. While they are here they are also among the
/// calendar's `items`, so they are drawn, changed and deleted like all others.
struct GoogleOlder {
    static let length: TimeInterval = 90 * 86400
    /// The view with its margins touches two pieces, and the days kept around it one more on each side.
    static let most = 4
    /// A piece in view is read again after this long: the sync does not tell about changes there.
    static let fresh: TimeInterval = 600

    /// Piece, calendar, Google id.
    var pieces: [Int: [String: [String: GEvent]]] = [:]
    var readAt: [Int: Date] = [:]
    /// The pieces on screen. Nil: the view is inside the synced window.
    var wanted: ClosedRange<Int>?
    var isReading = false
    /// Could not be read: not again before the view moves or the next round.
    var failed: Set<Int> = []
    private(set) var expired = false
    /// What we wrote while a piece was being read: that answer is older.
    var written: Set<[String]> = []

    static func piece(_ d: Date) -> Int { Int((d.timeIntervalSinceReferenceDate / length).rounded(.down)) }
    static func range(_ i: Int) -> DateInterval { DateInterval(start: Date(timeIntervalSinceReferenceDate: Double(i) * length), duration: length) }

    func has(_ cal: String, _ gid: String) -> Bool { pieces.values.contains { $0[cal]?[gid] != nil } }
    /// The event is an ordinary one from now on, or gone.
    mutating func release(_ cal: String, _ gid: String) { for i in pieces.keys { pieces[i]?[cal]?[gid] = nil } }
    /// Something changed that no round tells about: every piece is read again when it is on screen, also one that is being read now.
    mutating func expire() { readAt = [:]; expired = true }
    mutating func began() { isReading = true; written = []; expired = false }
    mutating func ended(_ i: Int, complete: Bool) {
        isReading = false
        if !complete { failed.insert(i) } else if !expired { readAt[i] = Date() }
    }
    /// The next piece to read, the newest first.
    var missing: Int? { wanted?.reversed().first { i in !failed.contains(i) && readAt[i].map { -$0.timeIntervalSinceNow > Self.fresh } ?? true } }
}

extension GoogleStore {
    /// What is on screen now, with its margins.
    func shows(_ range: DateInterval) {
        let from = window().start
        older.wanted = range.start < from ? GoogleOlder.piece(range.start)...GoogleOlder.piece(min(range.end, from)) : nil
        older.failed = []
        readOlder()
    }

    /// `full`: the round read a calendar in full, so the window may begin later than before.
    func olderAfterRound(full: Bool) {
        if full { older.expire() }
        older.failed = []
        readOlder()
    }

    /// One piece after the other. What is on screen is asked again after each, so a scroll through years reads only where it stops.
    /// After a failure the next step of the view or the next sync round tries again.
    func readOlder() {
        guard !older.isReading, !isClosed, let i = older.missing else { return }
        let api = api, ids = calendars.map(\.id).filter(hasSynced)
        guard !ids.isEmpty else { return }
        older.began()
        track(1)
        Task.detached {
            let (found, complete) = await Self.piece(i, of: ids, api: api)
            Self.runLoopDeliverOrCustom(self) { s in
                s.track(-1)
                s.older.ended(i, complete: complete)
                guard !s.isClosed else { return }
                s.took(found, piece: i)
                s.readOlder()
            }
        }
    }

    /// The events of a piece by calendar, a few calendars at a time. A calendar that could not be read is left out. `complete`: false
    /// when it is worth another try.
    nonisolated private static func piece(_ i: Int, of ids: [String], api: GoogleCalendarAPI) async -> (found: [String: [String: GEvent]], complete: Bool) {
        var found: [String: [String: GEvent]] = [:], complete = true, left = ids[...]
        await withTaskGroup(of: (String, Result<[String: GEvent], Error>).self) { group in
            func startNext() {
                guard let id = left.popFirst() else { return }
                group.addTask {
                    do {
                        // a sync that ends after one full round
                        var s = GoogleCalendarSync()
                        while !s.apply(try await api.events(calendarID: id, request: s.nextRequest(), window: GoogleOlder.range(i))) {}
                        return (id, .success(s.items))
                    } catch { return (id, .failure(error)) }
                }
            }
            for _ in 0..<4 { startNext() }
            while let (id, r) = await group.next() {
                switch r {
                case .success(let items): found[id] = items
                case .failure(GoogleCalendarAPI.APIError.status(404, _)): break
                case .failure(GoogleCalendarAPI.APIError.status(403, let why)) where !why.contains("ateLimitExceeded"): break
                case .failure(let e): complete = false; Log.error(.sync, "google older events not read", .id(id), .error(e))
                }
                startNext()
            }
        }
        return (found, complete)
    }

    private func took(_ found: [String: [String: GEvent]], piece i: Int) {
        let before = older.pieces, from = window().start
        for (cal, items) in found {
            drop(piece: i, of: cal)
            // an event of the synced window stays as the sync has it; one from before it that we changed comes back to its piece
            let new = items.filter { gid, g in
                (syncs[cal]?.items[gid] == nil || older.has(cal, gid) || g.end.flatMap { GoogleMapping.date($0, zone: zone) }.map { $0 <= from } == true)
                    && !older.written.contains([cal, gid])
            }
            older.pieces[i, default: [:]][cal] = new
            for (gid, g) in new {
                syncs[cal]?.upsert(g)
                // it may reach into a piece read before
                for k in older.pieces.keys where older.pieces[k]?[cal]?[gid] != nil { older.pieces[k]?[cal]?[gid] = g }
            }
            // a series made here gives way to its occurrences
            if let s = syncs[cal] { syncs[cal] = s.applying([]) }
        }
        let middle = older.wanted.map { ($0.lowerBound + $0.upperBound) / 2 } ?? i
        while older.pieces.count > GoogleOlder.most, let far = older.pieces.keys.max(by: { abs($0 - middle) < abs($1 - middle) }) { drop(piece: far) }
        guard older.pieces != before else { return }
        rebuild()
        onChange?()
    }

    private func drop(piece i: Int, of cal: String) {
        let gone = older.pieces[i]?[cal] ?? [:]
        older.pieces[i]?[cal] = nil
        for gid in gone.keys where !older.has(cal, gid) { syncs[cal]?.remove(gid) }
    }
    private func drop(piece i: Int) {
        for cal in (older.pieces[i] ?? [:]).keys { drop(piece: i, of: cal) }
        older.pieces[i] = nil; older.readAt[i] = nil
    }

    /// The view is back in the synced window: the older events go with the next round.
    func forgetOlder() {
        guard older.wanted == nil, !older.isReading else { return }
        older.pieces = [:]; older.readAt = [:]
    }

    /// A calendar as the sync knows it: what a round starts from and what the cache file gets.
    func withoutOlder(_ cal: String) -> GoogleCalendarSync? {
        guard var s = syncs[cal] else { return nil }
        for p in older.pieces.values { for gid in (p[cal] ?? [:]).keys { s.remove(gid) } }
        return s
    }
    var syncsWithoutOlder: [String: GoogleCalendarSync] {
        older.pieces.isEmpty ? syncs : Dictionary(uniqueKeysWithValues: syncs.keys.map { ($0, withoutOlder($0)!) })
    }

    /// A round's answer with the older events in it again. One that the round brought itself was moved into the window: it is ordinary now.
    func withOlder(_ sync: GoogleCalendarSync, _ cal: String) -> GoogleCalendarSync {
        var s = sync
        for p in older.pieces.values {
            for (gid, g) in p[cal] ?? [:] { if sync.items[gid] == nil { s.upsert(g) } else { older.release(cal, gid) } }
        }
        return s
    }
}
