import Foundation
import HorionKit

/// Which of our writes to Google are on the way, and what waits for them. Writes to one event or series go one after the other, or an
/// older one could arrive last; edits made meanwhile become one write.
struct GoogleWriteQueue {
    typealias Report = GoogleStore.Report
    /// `base`: the event before the edits that wait.
    struct Waiting { var edit: (event: CalendarEvent, base: CalendarEvent, notify: Bool, report: Report?)?; var delete: (span: EditSpan, notify: Bool)? }

    /// By event id (nil: deleted here). Every rebuild lays them over the server's copy, so a change does not jump back before its own
    /// answer arrives. `token` says which write set the entry.
    private var open: [String: (token: Int, event: CalendarEvent?)] = [:]
    private var waiting: [String: Waiting] = [:]
    /// Events without an address at Google yet: an insert or a move to another calendar has not come back.
    var homeless: Set<String> = []
    /// The newest write per event or series: the next one waits for it.
    private var last: [String: (token: Int, task: Task<Void, Never>)] = [:]
    private var lastToken = 0

    var shown: [String: CalendarEvent?] { open.mapValues(\.event) }

    mutating func begin(_ shows: [String: CalendarEvent?]) -> Int {
        lastToken += 1
        for (id, e) in shows { open[id] = (lastToken, e) }
        return lastToken
    }
    /// Another copy of an event whose write is on the way.
    mutating func show(_ e: CalendarEvent) { open[e.id]?.event = e }
    func before(_ key: String?) -> Task<Void, Never>? { key.flatMap { last[$0]?.task } }
    mutating func add(_ task: Task<Void, Never>, _ token: Int, on key: String?) { if let key { last[key] = (token, task) } }
    mutating func end(_ token: Int, _ ids: some Sequence<String>, on key: String?) {
        if let key, last[key]?.token == token { last[key] = nil }
        for id in ids where open[id]?.token == token { open[id] = nil }
    }

    /// An edit of one occurrence waits for any write of the same event. My reply does not: it is a request of its own.
    func mustWait(_ e: CalendarEvent, old: CalendarEvent, span: EditSpan) -> Bool {
        homeless.contains(e.id) || open[e.id] != nil && span == .this && old.status == e.status
    }
    mutating func hold(_ e: CalendarEvent, old: CalendarEvent, notify: Bool, report: Report?) {
        show(e)
        let w = waiting[e.id]?.edit
        waiting[e.id, default: Waiting()].edit = (e, w?.base ?? old, notify || w?.notify == true, report ?? w?.report)
    }
    mutating func holdDelete(_ id: String, span: EditSpan, notify: Bool) {
        open[id]?.event = nil
        waiting[id, default: Waiting()].delete = (span, notify)
    }
    mutating func cancelDelete(_ e: CalendarEvent) -> Bool {
        guard waiting[e.id]?.delete != nil else { return false }
        waiting[e.id]?.delete = nil
        show(e)
        return true
    }
    mutating func take(_ id: String) -> Waiting? { waiting.removeValue(forKey: id) }
    /// What can go now.
    mutating func takeReady() -> [(id: String, Waiting)] {
        let ids = waiting.keys.filter { open[$0] == nil && !homeless.contains($0) }
        return ids.map { ($0, waiting.removeValue(forKey: $0)!) }
    }
    mutating func takeAll() -> [Waiting] { defer { waiting = [:] }; return Array(waiting.values) }

    /// Another time zone: all-day events stay on their day.
    mutating func keepDays(_ same: (CalendarEvent) -> CalendarEvent) {
        open = open.mapValues { ($0.token, $0.event.map(same)) }
        waiting = waiting.mapValues { w in var w = w; w.edit = w.edit.map { (same($0.event), same($0.base), $0.notify, $0.report) }; return w }
    }
}
