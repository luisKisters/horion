import Foundation
import Observation
import HorionKit

/// What was edited and is not in the store yet, what undo takes back, and every write to the store. It knows nothing of the screen:
/// after a write `AppModel` (Editing.swift) reads the events again, selects, and says what happened.
@MainActor @Observable
final class EditSession {
    @ObservationIgnored private let store: CalendarStore
    /// The event being created (drag, double-click, C): drawn dashed on the grid, shown with Save / Discard in the panel.
    /// It lives only here until it is saved (`saveDraft`, `settleDraft`).
    var draft: CalendarEvent?
    /// Typed text on its way to the store. `base`: the event before the typing began.
    private(set) var pendingEdit: (event: CalendarEvent, base: CalendarEvent, span: EditSpan)?
    @ObservationIgnored private var editTimer: Timer?
    /// A change to a repeating event that waits for the recurring-edit dialog: drawn on the grid until it is chosen or cancelled.
    var recurringEdit: RecurringEdit?
    /// The custom repeat rows' rule while the Repeat menu is open: written once when the menu closes, so guests hear about it once.
    /// Only the rule is held: it is written onto the event as it is then.
    var heldRule: (id: String, rule: Recurrence?)?
    /// Changes to events with guests that are not sent yet, by event id (v4 Phase 7b).
    var unsent: [String: UnsentEdit] = [:]
    /// Held changes on the way to the store, as they were sent: a second Send waits for the answer.
    private(set) var sending: [String: UnsentEdit] = [:]
    /// New events whose Google Meet link is made when they are saved.
    var newMeet: Set<String> = []
    /// Times an event had before it was made all-day, so switching back restores them.
    var timedBefore: [String: DateInterval] = [:]
    var undoStack = UndoStack()

    init(store: CalendarStore) { self.store = store }

    /// An event with what was edited in it. Nil: nothing was.
    func edited(_ id: String) -> CalendarEvent? {
        if let d = draft, d.id == id { return d }
        if let r = recurringEdit, r.edited.id == id { return r.edited }
        if let u = unsent[id] { return u.edited }
        if let p = pendingEdit, p.event.id == id { return p.event }
        return nil
    }

    // MARK: Typed text

    /// Real stores (EventKit -> Google/iCloud) sync every save over the network: typing is written once, when it pauses (`flush`).
    func type(_ e: CalendarEvent, base: CalendarEvent, span: EditSpan, flush: @escaping @MainActor () -> Void) {
        pendingEdit = (e, pendingEdit.flatMap { $0.event.id == e.id ? $0.base : nil } ?? base, span)
        editTimer?.invalidate()
        let t = Timer(timeInterval: 0.6, repeats: false) { _ in MainActor.assumeIsolated { flush() } }
        RunLoop.main.add(t, forMode: .common)
        editTimer = t
    }

    /// Takes the typed text out, to write it or to keep it elsewhere.
    func takePending() -> (event: CalendarEvent, base: CalendarEvent, span: EditSpan)? {
        editTimer?.invalidate(); editTimer = nil
        defer { if pendingEdit != nil { pendingEdit = nil } }
        return pendingEdit
    }

    // MARK: What the edits follow

    /// The stored event changed while edits of it are held (a rule read later or changed elsewhere, a Meet link that Google made):
    /// the held copy follows, so Send update does not write the old value back. What the user changed stays.
    func follow(_ index: EventIndex) {
        for (id, var u) in unsent {
            let stored = index.event(id: id)
            var follows = u.followMeetLink(stored)
            if u.base.recurrence == u.edited.recurrence, let r = stored?.recurrence, r != u.base.recurrence {
                u.base.recurrence = r; u.edited.recurrence = r; follows = true
            }
            if follows { unsent[id] = u }
        }
    }

    /// Another time zone: all-day events stay on their day.
    func keepDays(from old: CalendarMath, in m: CalendarMath) {
        func same(_ e: CalendarEvent) -> CalendarEvent { m.keepingDay(e, from: old) }
        func same(_ u: UnsentEdit) -> UnsentEdit { UnsentEdit(base: same(u.base), edited: same(u.edited)) }
        draft = draft.map(same)
        pendingEdit = pendingEdit.map { (same($0.event), same($0.base), $0.span) }
        unsent = unsent.mapValues(same)
        sending = sending.mapValues(same)
        heldBack = heldBack.mapValues(same)
        if let r = recurringEdit { recurringEdit?.base = same(r.base); recurringEdit?.edited = same(r.edited); recurringEdit?.old = r.old.map(same) }
        undoStack.map(same)
    }

    // MARK: Writes

    /// A new event. `notify`: its guests get the invitation.
    func create(_ e: CalendarEvent, notify: Bool = false) throws -> CalendarEvent {
        let saved = try logged("save new event failed", e) { try store.create(e, notify: notify) }
        undoStack.push(.created(saved))
        return saved
    }

    /// `base`: the event as it was when the edit began; only what differs is written. `old`: undo goes back to it.
    @discardableResult
    func update(_ e: CalendarEvent, base: CalendarEvent, span: EditSpan, old: CalendarEvent? = nil) throws -> CalendarEvent {
        let moves = takesSeriesAlong(e, from: base), span = moves ? .all : span
        let saved = try logged("save event failed", e, span) { try store.update(e, base: base, span: span, notify: false, done: nil) }
        rememberSeries(e, moves ? nil : store.seriesChange)      // another calendar has its own undo
        // the id of an event of this Mac holds its start; a change to a whole series says nothing about this occurrence's new id
        if span != .all { renamed(e.id, to: saved.id) }
        if var old {
            // a whole series in another calendar: a store may return its first event, and undo changes only the calendar
            if moves { (old.start, old.end, old.isAllDay) = (saved.start, saved.end, saved.isAllDay) }
            undoStack.push(.updated(old: old, new: saved))
        }
        return saved
    }

    /// A calendar takes a series only as a whole.
    func takesSeriesAlong(_ e: CalendarEvent, from base: CalendarEvent) -> Bool { e.calendarID != base.calendarID && store.repeats(base) }

    /// The last change or delete of a series can be undone.
    private(set) var seriesCanBeUndone = false
    private func rememberSeries(_ e: CalendarEvent, _ change: UUID?) {
        seriesCanBeUndone = change != nil
        if let change { undoStack.push(.series(e, change)) }
    }

    /// The store knows the event by another id now: so do the changes that can still be undone.
    private func renamed(_ id: String, to new: String) {
        guard id != new else { return }
        undoStack.map { var e = $0; if e.id == id { e.id = new }; return e }
    }

    func delete(_ e: CalendarEvent, span: EditSpan, notify: Bool) throws {
        // undo brings back what was saved, without a change that was never sent
        let saved = unsent[e.id]?.base ?? e
        try logged("delete event failed", e, span) { try store.delete(e, span: span, notify: notify) }
        unsent[e.id] = nil; sending[e.id] = nil
        if span == .this { undoStack.push(.deleted(saved)) } else { rememberSeries(e, store.seriesChange) }
    }

    /// A new rule without a question (no occurrence before this one, or quit) goes to the whole series.
    func spanToSend(_ id: String, _ span: EditSpan) -> EditSpan {
        unsent[id].map { $0.base.recurrence != $0.edited.recurrence && $0.base.seriesID != nil } == true && span == .this ? .all : span
    }

    /// Writes one held change. The hold is cleared only once the store took it (Google: once Google answered); a failed write keeps
    /// the edits. `done` gets nil, or why it failed.
    func send(_ id: String, span: EditSpan, notify: Bool, done: @escaping @MainActor (String?) -> Void) throws {
        guard let u = unsent[id], sending[id] == nil else { return }       // on the way: its answer comes
        sending[id] = u
        let span = spanToSend(id, span)
        do {
            // a store in memory answers before it returns
            var change: UUID?, sent = false
            _ = try logged("send held change failed", u.edited, span) {
                try store.update(u.edited, base: u.base, span: span, notify: notify) { [weak self] why in
                    self?.answered(id, failed: why != nil)
                    if why == nil { self?.rememberSeries(u.base, sent ? change : self?.store.seriesChange) }
                    done(why)
                }
            }
            change = store.seriesChange; sent = true
        } catch { sending[id] = nil; throw error }
    }

    private func answered(_ id: String, failed: Bool) {
        guard let sent = sending.removeValue(forKey: id), let now = unsent[id] else { return }
        if failed {
            if !EditorRows.sharedChanged(now.base, now.edited) { unsent[id] = nil }
        } else if now.edited != sent.edited {
            // edited again while it was on the way: what was sent is the new base
            let base = EditorRows.personal(of: now.base, onto: sent.edited)
            unsent[id] = EditorRows.sharedChanged(base, now.edited) ? UnsentEdit(base: base, edited: now.edited) : nil
        } else {
            unsent[id] = nil
        }
    }

    /// Takes a change back in the store. `current`: an event as it is now. Returns the event that is there again, or nil.
    func takeBack(_ change: EventChange, current: (String) -> CalendarEvent?) throws -> CalendarEvent? {
        switch change {
        case .created(let e):
            defer { unsent[e.id] = nil }
            // as it is now (it may have got a rule since): a repeating event goes with all its occurrences, not only the first
            let cur = current(e.id) ?? e
            let span: EditSpan = cur.isRecurring ? .all : .this
            // words written since have no undo of their own: the event can come back with them
            if Self.hasNewWords(cur, since: e) { let u = unsent[e.id]; try delete(cur, span: span, notify: false); heldBack[e.id] = u } else { try logged("undo create failed", cur) { try store.delete(cur, span: span, notify: false) } }
            return nil
        // put back without telling anyone (`create` without notify: no new invitations); the store may give it a new id
        case .series(let e, let change):
            guard store.undoSeries(change) else { throw CancellationError() }
            if let u = heldBack.removeValue(forKey: e.id) { unsent[e.id] = u }
            return e
        case .deleted(let e):
            let back = try logged("undo delete failed", e) { try store.restoreDeleted(e) }
            renamed(e.id, to: back.id)
            if var u = heldBack.removeValue(forKey: e.id) { u.base.id = back.id; u.edited.id = back.id; unsent[back.id] = u }
            return back
        case .updated(let old, let new):
            // Undo the move/resize only: text typed into the inspector since then stays.
            func moved(_ e: CalendarEvent) -> CalendarEvent { var e = e; e.start = old.start; e.end = old.end; e.isAllDay = old.isAllDay; e.calendarID = old.calendarID; return e }
            guard let u = unsent[new.id] else { let now = current(new.id) ?? new; return try update(moved(now), base: now, span: .this) }
            // guests that wait for "Send update" keep waiting: only the time goes back
            // on the store's own copy, which can be newer than the base: another guest list or a send on its way
            let near = DateInterval(start: min(new.start, u.base.start), end: max(new.end, u.base.end).addingTimeInterval(1))
            let now = store.events(in: near).first { $0.id == new.id } ?? u.base
            let saved = try update(moved(now), base: now, span: .this)
            var base = moved(u.base), edited = moved(u.edited)
            base.id = saved.id; edited.id = saved.id
            if let s = sending.removeValue(forKey: new.id) { sending[saved.id] = UnsentEdit(base: moved(s.base), edited: moved(s.edited)) }
            unsent[new.id] = nil
            unsent[saved.id] = EditorRows.sharedChanged(base, edited) ? UnsentEdit(base: base, edited: edited) : nil
            return saved
        case .discarded: return nil
        }
    }

    /// What was not sent yet of a new event that Undo took away: a second Undo brings it back too.
    private var heldBack: [String: UnsentEdit] = [:]
    static func hasNewWords(_ e: CalendarEvent, since was: CalendarEvent) -> Bool {
        let placed = GoogleMapping.placedLink(was)      // Google gives a call link back in the place or the notes
        return e.title != was.title || ![was.notes, placed.notes].contains(e.notes) || ![was.location, placed.location].contains(e.location) || e.recurrence != nil && was.recurrence == nil
    }

    private func logged<T>(_ what: StaticString, _ e: CalendarEvent, _ span: EditSpan = .this, _ write: () throws -> T) throws -> T {
        do { return try write() } catch { Log.error(.ui, what, .id(e.id), .span(span), .error(error)); throw error }
    }
}

/// Edits to an event with guests that are not sent yet (v4 Phase 7b): `base` is what the store has, `edited` what the editor shows.
struct UnsentEdit: Equatable {
    var base: CalendarEvent
    var edited: CalendarEvent

    /// A copy with a new Meet link: once Google made the link, the held change has it too. True: it changed.
    mutating func followMeetLink(_ stored: CalendarEvent?) -> Bool {
        guard edited.conferencing == GoogleMapping.newMeetLink, base.conferencing == edited.conferencing, let link = stored?.conferencing, link != base.conferencing else { return false }
        base.conferencing = link; edited.conferencing = link
        return true
    }
}

/// A change besides the time that one occurrence of a series got; the toast offers it to all of them.
struct SeriesChange: Equatable {
    var base: CalendarEvent
    var edited: CalendarEvent
    /// An occurrence as the series has it: the change is written through it.
    var twin: CalendarEvent
}

/// A change to a repeating event that waits for the recurring-edit dialog: `base` is what the store has, `edited` the change.
struct RecurringEdit: Equatable {
    var base: CalendarEvent
    var edited: CalendarEvent
    /// Undo goes back to it ("This event" only); nil for a change from the editor.
    var old: CalendarEvent?
    /// The held change of an event with guests: Send update (true) or Save without sending (false). Nil: no guests to tell.
    var notify: Bool?
    /// A new repeat rule (v21 `scope: ask`): the dialog offers All events and This and following only.
    var rule = false
}

