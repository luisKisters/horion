import Foundation
import HorionKit

/// Which of our writes to Google are on the way, and what waits for them. Writes to one event or series go one after the other, or an
/// older one could arrive last; edits of the same kind made meanwhile become one write.
struct GoogleWriteQueue {
    typealias Report = GoogleStore.Report
    /// `base`: the event before the edits that became this one. `hides`: what the delete takes off the screen at once.
    enum Step {
        case edit(CalendarEvent, base: CalendarEvent, span: EditSpan, notify: Bool, report: Report?)
        case delete(CalendarEvent, span: EditSpan, notify: Bool, hides: [String])
        var report: Report? { if case .edit(_, _, _, _, let r) = self { r } else { nil } }
    }

    /// By event id (nil: deleted here). Every rebuild lays them over the server's copy, so a change does not jump back before its own
    /// answer arrives. `token` says which write set the entry.
    private var open: [String: (token: Int, event: CalendarEvent?)] = [:]
    /// What was done to an event while a write of it was on the way, in order.
    private var waiting: [String: [Step]] = [:]
    /// Events without an address at Google yet: an insert or a move to another calendar has not come back.
    var homeless: Set<String> = []
    /// The newest write per event or series: the next one waits for it.
    private var last: [String: (token: Int, task: Task<Void, Never>)] = [:]
    private var lastToken = 0

    var shown: [String: CalendarEvent?] {
        var out = open.mapValues(\.event)
        for (id, steps) in waiting {
            switch steps.last {
            case .edit(let e, _, _, _, _)?: out[id] = .some(e)
            case .delete(_, _, _, let hides)?: for h in hides { out[h] = .some(nil) }
            case nil: break
            }
        }
        return out
    }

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
        isHeld(e.id) || open[e.id] != nil && span == .this && old.status == e.status
    }
    /// It has no address, or something waits already: what comes now goes after that.
    func isHeld(_ id: String) -> Bool { homeless.contains(id) || waiting[id] != nil }

    /// Something waits for it or is on the way.
    func isBusy(_ id: String) -> Bool { open[id] != nil || waiting[id] != nil }
    var hasWaiting: Bool { !waiting.isEmpty }

    mutating func hold(_ e: CalendarEvent, old: CalendarEvent, span: EditSpan, notify: Bool, report: Report?) {
        show(e)
        // edits of the same kind become one; a reply stays apart, as Google takes it in a request of its own
        if case .edit(let w, let base, span, let told, let r)? = waiting[e.id]?.last, w.status == base.status, e.status == old.status {
            waiting[e.id]!.removeLast()
            waiting[e.id]!.append(.edit(e, base: base, span: span, notify: notify || told, report: report ?? r))
        } else {
            waiting[e.id, default: []].append(.edit(e, base: old, span: span, notify: notify, report: report))
        }
    }
    mutating func holdDelete(_ e: CalendarEvent, span: EditSpan, notify: Bool, hides: [String]) {
        waiting[e.id, default: []].append(.delete(e, span: span, notify: notify, hides: hides))
    }
    /// Undo of a delete that waits. False: none does.
    mutating func cancelDelete(_ id: String) -> Bool {
        guard case .delete? = waiting[id]?.last else { return false }
        waiting[id]!.removeLast()
        if waiting[id]!.isEmpty { waiting[id] = nil }
        return true
    }
    mutating func take(_ id: String) -> [Step] { waiting.removeValue(forKey: id) ?? [] }
    /// The steps of an event that can go now. All but the first are given back with `giveBack`.
    mutating func takeReady() -> (id: String, steps: [Step])? {
        guard let id = waiting.keys.first(where: { open[$0] == nil && !homeless.contains($0) }) else { return nil }
        return (id, take(id))
    }
    mutating func giveBack(_ id: String, _ steps: some Sequence<Step>) { let s = Array(steps); if !s.isEmpty { waiting[id] = s } }
    mutating func takeAll() -> [Step] { defer { waiting = [:] }; return waiting.values.flatMap { $0 } }

    /// Another time zone: all-day events stay on their day.
    mutating func keepDays(_ same: (CalendarEvent) -> CalendarEvent) {
        open = open.mapValues { ($0.token, $0.event.map(same)) }
        waiting = waiting.mapValues { $0.map {
            switch $0 {
            case .edit(let e, let base, let span, let notify, let report): .edit(same(e), base: same(base), span: span, notify: notify, report: report)
            case .delete(let e, let span, let notify, let hides): .delete(same(e), span: span, notify: notify, hides: hides)
            }
        } }
    }
}
