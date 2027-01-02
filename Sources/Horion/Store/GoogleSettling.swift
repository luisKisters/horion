import Foundation
import HorionKit

/// A new time for a series, or its cut in two by "This and following": until a round has brought the days as they are then, those here have
/// the old time, the old series and the old ids. What is done to them meanwhile waits for that round.
extension GoogleStore {
    struct Settling {
        /// Changes on the way, or taken and not in a round yet.
        var open = 0
        /// The occurrence that was moved with "All events". It shows its new time already, so another change to all of them need not wait.
        var moved: String?
        var waits: Set<String> = []
        /// Where each day goes, and the series that has it then.
        var goes: [String: Date] = [:], series = ""
    }

    /// `days`: those that change. `into`: their series afterwards. Returns the key for `run`.
    func settle(_ cal: String, _ master: String, into series: String, days: [CalendarEvent], old: CalendarEvent, new: CalendarEvent, all: Bool) -> String {
        let key = "\(cal)/\(master)"
        var s = settling[key] ?? Settling()
        s.open += 1; s.series = series; s.moved = all ? new.id : nil
        let by = new.start.timeIntervalSince(old.start)
        // weekdays go by the series' own time zone
        let m = CalendarMath(timeZone: old.isAllDay || new.isAllDay ? zone : TimeZone(identifier: old.timeZoneID) ?? zone)
        // of several weekdays only the moved one goes to another day (`SeriesShift`): the others get the new time alone
        let several = [seriesRules[key] ?? nil, old.recurrence].contains { $0.map { $0.frequency == .weekly && $0.weekdays.count > 1 } ?? false }
        let weekday = { (d: Date) in m.calendar.component(.weekday, from: d) }, later = m.minutesSinceMidnight(new.start) - m.minutesSinceMidnight(old.start)
        for e in days {
            let at = s.goes[e.id] ?? e.start
            s.goes[e.id] = e.id == new.id ? new.start : several && weekday(at) != weekday(old.start) ? m.shift(at, days: 0, minutes: later) : at + by
        }
        s.waits.formUnion(days.map(\.id)); if all { s.waits.remove(new.id) }
        queue.homeless.formUnion(s.waits)
        settling[key] = s
        return key
    }

    func isMoved(_ id: String) -> Bool { settling.values.contains { $0.moved == id } }

    /// A write has its answer. A new time for a series that Google took is in the next round that begins; until then it stays on screen.
    func ended(_ token: Int, _ ids: some Sequence<String>, on key: String?, settles: String?, taken: Bool) {
        guard let settles, taken else {
            queue.end(token, ids, on: key)
            if let settles { settled(settles) }
            return
        }
        queue.end(token, [], on: key)
        let ids = Array(ids)
        afterRound.append((rounds + 1, String(settles[..<settles.lastIndex(of: "/")!]), { [weak self] in
            self?.queue.end(token, ids, on: nil)
            self?.settled(settles)
        }))
    }

    /// Google did not take the change, or a round has brought it.
    private func settled(_ key: String) {
        guard var s = settling[key] else { return }
        s.open -= 1
        settling[key] = s.open > 0 ? s : nil
        if s.open <= 0 { queue.homeless.subtract(s.waits) }
    }

    /// A round is in. True: something that waited for it can go.
    func roundIsIn(_ has: (String) -> Bool) -> Bool {
        findDays()
        let due = afterRound.filter { $0.round <= rounds && has($0.cal) }
        afterRound.removeAll { $0.round <= rounds && has($0.cal) }
        for d in due { d.work() }
        return !due.isEmpty
    }

    /// A day has another id at Google once its series has another time. One that something waits for keeps the id the app knows it by.
    private func findDays() {
        for (key, s) in settling {
            let cal = String(key[..<key.lastIndex(of: "/")!]), items = syncs[cal]?.items ?? [:]
            let days = items.filter { $0.value.recurringEventId == s.series }.compactMap { gid, g in g.start.flatMap { GoogleMapping.date($0, zone: zone) }.map { (gid: gid, start: $0) } }
            for (id, at) in s.goes where queue.isBusy(id) && list.refs[id].map({ items[$0.gid] == nil }) != false {
                guard let day = days.min(by: { abs($0.start.timeIntervalSince(at)) < abs($1.start.timeIntervalSince(at)) }), abs(day.start.timeIntervalSince(at)) < 12 * 3600 else { continue }
                for (k, v) in aliases where v == id { aliases[k] = nil }
                aliases["\(cal)/\(day.gid)"] = id
            }
        }
    }
}
