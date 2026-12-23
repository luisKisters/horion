import Foundation
import HorionKit

/// Creating, changing, deleting and undoing events: what the screen does with it. What is edited, and the writes: `EditSession`.
extension AppModel {
    // MARK: Create

    /// Starts a draft: nothing is written to the store until it is saved. An open draft is settled first.
    @discardableResult
    func createEvent(start: Date, end: Date, allDay: Bool = false) -> CalendarEvent? {
        settleDraft()
        if let d = draft { select(eventID: d.id); return nil }      // its save failed, or it asks about its guests: it stays
        let e = newEvent(start: start, end: end, allDay: allDay)
        edits.draft = e
        select(eventID: e.id, focusTitle: true)
        reload()
        return e
    }

    /// `C`: at the cursor, else the next free half hour of today.
    func createAtNextFreeSlot() {
        settleDraft()
        if visibleCursor != nil { createAtCursor(); return }
        let day = math.startOfDay(now), from = math.minutesSinceMidnight(now)
        let dur = settings.defaultDurationMinutes
        let dayEvents = index.events(in: DateInterval(start: day, end: math.addDays(day, 1)))
            .filter { !$0.isAllDay && !hiddenCalendars.contains($0.calendarID) }
            .map { (start: $0.start < day ? 0 : math.minutesSinceMidnight($0.start),
                    end: $0.end >= math.addDays(day, 1) ? 1440 : math.minutesSinceMidnight($0.end)) }
        guard let startMin = FreeSlot.next(from: from + 1, duration: dur, busy: dayEvents) else { showToast("No free slot left today"); return }
        showWeekend(of: day)
        if !visibleDays.contains(where: { math.isSameDay($0, day) }) { go(to: day) }
        let s = math.date(on: day, minutes: startMin)
        createEvent(start: s, end: s.addingTimeInterval(Double(dur) * 60))
    }

    /// Write-through edit from the inspector. Not undoable (text editing has its own undo).
    func updateSelected(span: EditSpan = .this, _ change: (inout CalendarEvent) -> Void) {
        // without the Repeat menu's held steps: they are written only when the menu closes (Esc drops them)
        guard let id = selectedEventID, var e = eventWithoutHeldRule(id), isWritable(e) else { return }
        let before = e
        change(&e)
        if e.end < e.start { e.end = e.start }
        if e == before { return }
        if e.title != before.title && !panelState.titleTyped { panelState.titleTyped = true }
        let textOnly = e.start == before.start && e.end == before.end && e.isAllDay == before.isAllDay && e.calendarID == before.calendarID
        if draft?.id == e.id {
            edits.draft = e
            if textOnly { patchLayout(e) } else { reload() }
            return
        }
        if holdUnsent(before: before, after: e) { return }
        if !textOnly && e.calendarID == before.calendarID && askSpan(base: before, edited: e, old: nil, notify: nil) { return }
        if store.coalescesTextEdits && textOnly {
            edits.type(e, base: before, span: span) { [weak self] in self?.flushPendingEdit() }
            patchLayout(e)
            return
        }
        flushPendingEdit()
        commit(e, base: before, span: span, old: nil)
    }

    /// Writes a coalesced text edit to the store now (called by the debounce timer, before selection changes, undo, delete and quit).
    func flushPendingEdit() {
        guard let p = edits.takePending() else { return }
        commit(p.event, base: p.base, span: p.span, old: nil)
    }

    /// A failed save reads the events again, so the grid shows what is stored and not text that only looks saved.
    func commit(_ e: CalendarEvent, base: CalendarEvent, span: EditSpan, old: CalendarEvent?) {
        // a calendar takes a series only as a whole
        let whole = e.calendarID != base.calendarID && store.repeats(base)
        do {
            let saved = try edits.update(e, base: base, span: whole ? .all : span, old: old)
            wrote(saved)
            if whole { showToast("The whole series moved to \(calendarInfo(e.calendarID)?.title ?? "the other calendar")") }
            if let old { showToast(undoToastText(old: old, new: saved), undo: true) }
            selectedEventID = saved.id
        } catch { showToast((error as? LocalizedError)?.errorDescription ?? "Could not save event"); storeChanged() }
    }

    func requestDeleteSelected() {
        guard let e = selectedEvent, isWritable(e) else { return }
        if isDraftOpen { throwAwayDraft(); return }
        if store.repeats(e) { deleteNotify = deleteNeedsGuestDialog(e); spanChoice = .this; overlay = .deleteRecurring(e.id); return }
        if deleteNeedsGuestDialog(e) { askGuests(.deleteWithGuests(e.id)) } else { delete(e, span: .this) }
    }

    @discardableResult
    func delete(_ e: CalendarEvent, span: EditSpan, notify: Bool = false) -> Bool {
        flushPendingEdit()
        do {
            try edits.delete(e, span: span, notify: notify)
            selectedEventID = nil
            wrote()
            overlay = nil
            showToast("Deleted \u{201C}\(e.title.isEmpty ? "(No title)" : e.title)\u{201D}", undo: true)
            return true
        } catch { showToast("Could not delete event"); return false }
    }

    func undo() {
        flushPendingEdit()
        // The pill offering this undo goes at once, whether its button or Cmd-Z ran it.
        if toast?.undo == true { toast = nil }
        guard let change = edits.undoStack.pop() else { showToast("Nothing to undo"); return }
        var back: CalendarEvent?
        defer { wrote(back) }
        if case .discarded(let e) = change {
            settleDraft()
            guard draft == nil else { return }
            if !visibleDays.contains(where: { math.isSameDay($0, e.start) }) { go(to: e.start) }
            deselect()
            restoreDraft(e, was: e.id)
            return
        }
        do {
            back = try edits.takeBack(change) { event(id: $0) }
            if let back { selectedEventID = back.id }
        } catch { showToast("Could not undo") }
        if case .created(let e) = change, selectedEventID == e.id { selectedEventID = nil }
    }

    // MARK: The new event

    /// An empty event with its calendar's defaults.
    func newEvent(start: Date, end: Date, allDay: Bool) -> CalendarEvent {
        let cal = newEventCalendarID ?? ""
        return CalendarEvent(calendarID: cal, title: "", start: start, end: end, isAllDay: allDay, reminders: store.defaultReminders(calendarID: cal, allDay: allDay),
                             availability: EditorRows.defaultAvailability(allDay: allDay), timeZoneID: math.timeZone.identifier)
    }

    /// Writes the event (untitled becomes "New event"). It stays open, as a saved event. `notify`: guests get the invitation: only
    /// when that was chosen (`PanelGuestMail`).
    func saveDraft(notify: Bool = false) {
        closePanelMenu()        // the Repeat menu's held steps go into the draft first
        commitFields()
        guard var d = draft else { return }
        d.title = d.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if d.title.isEmpty { d.title = "New event" }
        if edits.newMeet.contains(d.id) { d.conferencing = newMeetLink(d) }
        // saved first, closed second: a failed save keeps the draft with all that was typed, to try again
        let saved: CalendarEvent
        do { saved = try edits.create(d, notify: notify) } catch {
            showToast("\((error as? LocalizedError)?.errorDescription ?? "Could not save event"). Your changes are kept.")
            return
        }
        let open = isDraftOpen
        closeDraft()
        storeChanged(near: saved)      // the saved event shows at once, before the store's change notification
        if open {
            select(eventID: saved.id)
            resignTextFocus()      // done with typing: the next Esc closes the event
        }
    }

    /// The draft goes, silently (`throwAwayDraft` offers it back). Nothing was written, so nothing is.
    func discardDraft() {
        guard draft != nil else { return }
        closeDraft()
        reload()
    }

    private func closeDraft() {
        guard let d = draft else { return }
        edits.draft = nil
        panelState.inviteAsked = false
        edits.newMeet.remove(d.id)
        panelState.droppedOffer = nil
        panelMenus.open = nil
        edits.timedBefore[d.id] = nil
        titleFocusPending = false
        if selectedEventID == d.id { selectedEventID = nil }
    }

    /// The store refused a new event after its draft was closed (Google answers later): it comes back as the draft, unless another
    /// draft is open now. It opens when nothing else is open; else it waits as a block in the grid. The error toast says what happened.
    /// `tempID`: the id the saved event had until it was refused; text typed into it in the last 0.6 s comes along.
    func restoreDraft(_ e: CalendarEvent, was tempID: String) {
        // a copy's guests were held, not saved: the draft comes back without them, because a draft invites its guests when it is saved
        let held = edits.unsent.removeValue(forKey: tempID).map { u in var x = u.edited; x.attendees = u.base.attendees; return x }
        guard draft == nil else { return }
        var d = (edits.pendingEdit?.event.id == tempID ? edits.takePending()?.event : nil) ?? held ?? e; d.id = e.id
        if d.conferencing == GoogleMapping.newMeetLink { d.conferencing = ""; edits.newMeet.insert(d.id) }
        edits.draft = d
        if column == .agenda || selectedEventID == tempID { select(eventID: d.id) }
        reload()
    }

    /// ⌘Q: the last typed text and a draft with a title are saved, as clicking away would. False: the draft could not be saved.
    func prepareForQuit() -> Bool {
        flushPendingEdit()
        // one with guests was asked about before (`HorionApp`): still here, its save failed
        if draft.map(mailsGuests) != true { settleDraft() }
        return draft == nil
    }

    // MARK: Unsent changes

    var selectedUnsent: UnsentEdit? { selectedEventID.flatMap { edits.unsent[$0] } }

    /// Called by `updateSelected`: keeps a change to the shared fields in the editor until it is sent. My own fields (reminders,
    /// colour, calendar, reply) are written at once, under the held change. Returns false when the change is not held.
    func holdUnsent(before: CalendarEvent, after e: CalendarEvent) -> Bool {
        let held = edits.unsent[e.id]
        guard held != nil || (buffersUpdates(e) && EditorRows.sharedChanged(before, e)) else { return false }
        let base = held?.base ?? before
        let mine = EditorRows.personal(of: e, onto: base)
        // while a send is on the way, even an edit back to the base stays held: it must win over what was sent
        let keep = EditorRows.sharedChanged(base, e) || edits.sending[e.id] != nil
        edits.unsent[e.id] = keep ? UnsentEdit(base: mine, edited: e) : nil
        if mine != base {
            flushPendingEdit()
            // onto the store's copy: its shared fields may be newer than the base (a send on the way, a change from Google)
            let times = [base.start, base.end, e.start, e.end]
            let near = DateInterval(start: times.min()!.addingTimeInterval(-86400), end: times.max()!.addingTimeInterval(86400))
            let now = store.events(in: near).first { $0.id == e.id } ?? base
            commit(EditorRows.personal(of: e, onto: now), base: now, span: .this, old: nil)
        } else {
            reload()
        }
        return true
    }

    /// Send update (notify) or Save without sending: the held change goes to the store (a repeating event asks which occurrences first).
    func sendUnsent(notify: Bool) {
        guard let id = selectedEventID else { return }
        closePanelMenu()
        commitFields()
        if let u = edits.unsent[id], u.base.recurrence != u.edited.recurrence
            ? askRuleSpan(base: u.base, edited: u.edited, notify: notify) : askSpan(base: u.base, edited: u.edited, old: nil, notify: notify) { return }
        sendUnsent(id, notify: notify)
    }

    /// Writes one held change. The hold is cleared, and "Update sent" shown, only once the store took it (Google: once Google
    /// answered). A failed write keeps the edits and says why. Returns false when the write could not start.
    @discardableResult
    func sendUnsent(_ id: String, span: EditSpan = .this, notify: Bool) -> Bool {
        guard edits.unsent[id] != nil else { return false }
        do {
            try edits.send(id, span: span, notify: notify) { [weak self] why in
                guard let self else { return }
                if let why { self.showToast("\(why.hasSuffix(".") ? String(why.dropLast()) : why). Your changes are kept.") }
                self.storeChanged()
                if why == nil { self.showToast(notify ? "Update sent" : "Saved without sending") }
            }
            return true
        } catch { showToast("Could not save event. Your changes are kept."); return false }
    }

    /// Every held change, for the quit dialog. Returns false when one of them could not be started. Quit then waits up to 10 s
    /// for Google's answers, and a refused one keeps the app open (`AppDelegate.afterWrites`).
    @discardableResult
    func sendAllUnsent(notify: Bool) -> Bool {
        Array(edits.unsent.keys).sorted().reduce(true) { ok, id in sendUnsent(id, notify: notify) && ok }
    }

    /// Discard: the event goes back to what the store has.
    func discardUnsent() {
        guard let id = selectedEventID, edits.unsent[id] != nil else { return }
        closePanelMenu()
        edits.unsent[id] = nil
        storeChanged()
    }

    /// ⌘↩: send the held change, or save (and invite) the event being created.
    func sendShortcut() -> Bool {
        commitFields()
        if selectedUnsent != nil { sendUnsent(notify: true); return true }
        if isDraftOpen { saveDraft(notify: true); return true }
        return false
    }

    // MARK: Edit a repeating event

    /// A move or resize from the grid or the keyboard: a repeating event asks which occurrences first.
    func commitMove(_ e: CalendarEvent, old: CalendarEvent) {
        if askSpan(base: old, edited: e, old: old, notify: nil) { return }
        commit(e, base: old, span: .this, old: old)
    }

    /// A changed time of a repeating event (not the event being created) waits for the recurring-edit dialog. Returns false
    /// when nothing is asked. `old`: undo goes back to it (this occurrence only). `notify`: the held change of an event with guests.
    func askSpan(base: CalendarEvent, edited: CalendarEvent, old: CalendarEvent?, notify: Bool?) -> Bool {
        guard draft?.id != edited.id, store.repeats(base) else { return false }
        let timeChanged = base.start != edited.start || base.end != edited.end || base.isAllDay != edited.isAllDay
        guard timeChanged || notify != nil else { return false }
        flushPendingEdit()
        edits.recurringEdit = RecurringEdit(base: base, edited: edited, old: old, notify: notify)
        spanChoice = .this
        overlay = .editRecurring(edited.id)
        reload()
        return true
    }

    /// Return (or a click) on one of the recurring-edit dialog's buttons. Cancel puts the event back where it was (a held change
    /// of an event with guests stays held).
    func chooseEdit(_ id: String, _ choice: SpanChoice) {
        // Cancel: the overlay's didSet drops the held change
        guard let r = edits.recurringEdit, r.edited.id == id, let span = choice.span else { overlay = nil; return }
        edits.recurringEdit = nil
        overlay = nil
        if r.rule && r.notify == nil { saveRecurrence(r.edited, base: r.base, span: span); return }
        if let notify = r.notify {
            sendUnsent(id, span: span, notify: notify)
        } else if span == .this {
            commit(r.edited, base: r.base, span: .this, old: r.old)
        } else {
            // undo moves one occurrence back: not offered for a change to several
            do { try edits.update(r.edited, base: r.base, span: span); storeChanged(); selectedEventID = id } catch { showToast((error as? LocalizedError)?.errorDescription ?? "Could not save event"); storeChanged() }
        }
    }
}
