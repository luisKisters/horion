import Foundation
import HorionKit

/// Creating, changing, deleting and undoing events: what the screen does with it. What is edited, and the writes: `EditSession`.
extension AppModel {
    // MARK: Create

    /// Starts a draft: nothing is written to the store until it is saved. An open draft is settled first.
    @discardableResult
    func createEvent(start: Date, end: Date, allDay: Bool = false) -> CalendarEvent? {
        settleDraft()
        guard newEventCalendarID != nil else { showToast("There is no calendar you can write to. Add one in Settings."); return nil }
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
        let others = notMine
        let dayEvents = index.events(in: DateInterval(start: day, end: math.addDays(day, 1)))
            .filter { !$0.isAllDay && !others.contains($0.calendarID) }
            .map { (start: $0.start < day ? 0 : math.minutesSinceMidnight($0.start),
                    end: $0.end >= math.addDays(day, 1) ? 1440 : math.minutesSinceMidnight($0.end)) }
        guard let startMin = FreeSlot.next(from: from + 1, duration: dur, busy: dayEvents) else { showToast("No free slot left today"); return }
        showWeekend(of: day)
        if !visibleDays.contains(where: { math.isSameDay($0, day) }) { go(to: day) }
        let s = math.date(on: day, minutes: startMin)
        createEvent(start: s, end: s.addingTimeInterval(Double(dur) * 60))
    }

    /// Write-through edit from the inspector. A new time or calendar can be undone (text editing has its own undo).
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
        if !textOnly && e.calendarID == before.calendarID && askSpan(base: before, edited: e, old: before, notify: nil) { return }
        if textOnly && panelState.seriesBase?.id != e.id { panelState.seriesBase = before.seriesID != nil && store.repeats(before) ? before : nil }
        if store.coalescesTextEdits && textOnly {
            edits.type(e, base: before, span: span) { [weak self] in self?.flushPendingEdit() }
            patchLayout(e)
            return
        }
        flushPendingEdit()
        if textOnly { commitWords(e, base: before, span: span) } else { commit(e, base: before, span: span, old: before) }
    }

    /// Words, colour or reminders, changed in one occurrence of a series: says so, and offers the change to all of them.
    private func commitWords(_ e: CalendarEvent, base from: CalendarEvent, span: EditSpan) {
        let was = panelState.seriesBase
        guard let saved = commit(e, base: from, span: span, old: nil), var base = was, base.id == e.id else { return }
        base.id = saved.id
        panelState.seriesBase = base
        guard EditorRows.carry(from: base, to: saved, onto: base) != base, let twin = seriesTwin(of: base) else { return }
        showToast("Only this event changed", series: SeriesChange(base: base, edited: saved, twin: twin))
    }

    /// Another occurrence with the words of the series: they are this one's too, or those of a second one. A change to all is written
    /// through it, so one occurrence's own words never go to the others.
    private func seriesTwin(of base: CalendarEvent) -> CalendarEvent? {
        var near = [base]
        for after in [true, false] {
            var at = base
            for _ in 0..<4 {
                guard let next = store.occurrence(of: at, after: after) else { break }
                if near.contains(where: { EditorRows.carry(from: next, to: $0, onto: next) == next }) { return next }
                near.append(next); at = next
            }
        }
        return nil
    }

    /// "Change all", with what was typed since the offer.
    func changeSeries(_ c: SeriesChange) {
        flushPendingEdit()
        do {
            try edits.update(EditorRows.carry(from: c.base, to: event(id: c.edited.id) ?? c.edited, onto: c.twin), base: c.twin, span: .all)
            panelState.seriesBase = nil
            storeChanged()
            seriesToast("All events changed")
        } catch { showToast("Could not save event"); storeChanged() }
    }

    /// Writes a coalesced text edit to the store now (called by the debounce timer, before selection changes, undo, delete and quit).
    func flushPendingEdit() {
        guard let p = edits.takePending() else { return }
        commitWords(p.event, base: p.base, span: p.span)
    }

    /// A failed save reads the events again, so the grid shows what is stored and not text that only looks saved.
    @discardableResult
    func commit(_ e: CalendarEvent, base: CalendarEvent, span: EditSpan, old: CalendarEvent?) -> CalendarEvent? {
        let whole = edits.takesSeriesAlong(e, from: base)
        do {
            isWriting = true; defer { isWriting = false }
            let saved = try edits.update(e, base: base, span: span, old: old)
            wrote(saved)
            if let old { showToast(whole ? "The whole series moved to \(calendarInfo(e.calendarID)?.title ?? "the other calendar")" : undoToastText(old: old, new: saved), undo: true) }
            keepOpen(saved, for: e)
            return saved
        } catch { showToast((error as? LocalizedError)?.errorDescription ?? "Could not save event"); storeChanged(); return nil }
    }

    /// After a write the changed event is the open one. `saved` is what the store returned: for a whole series that can be its first
    /// event, and a store may give new ids; then the occurrence where `e` is.
    func keepOpen(_ saved: CalendarEvent, for e: CalendarEvent) {
        let open = math.isSameDay(saved.start, e.start) ? saved : occurrence(like: e) ?? saved
        if open.id != e.id, let times = edits.timedBefore.removeValue(forKey: e.id) { edits.timedBefore[open.id] = times }
        if selectedEventID == e.id { stayOpen(as: open) } else { opened = open; selectedEventID = open.id }
    }

    /// The open event has another id now (this Mac's calendars name an event by its start): its panel, menus and keyboard stay.
    private func stayOpen(as e: CalendarEvent) {
        isRenaming = true; defer { isRenaming = false }
        opened = e
        if selectedEventID != e.id { selectedEventID = e.id }
    }

    /// The occurrence of a series that has another id now: at the same time, else (its series moved) on the same day.
    private func occurrence(like e: CalendarEvent) -> CalendarEvent? {
        let day = math.startOfDay(e.start)
        let there = index.events(in: DateInterval(start: day, end: math.addDays(day, 1))).filter { $0.calendarID == e.calendarID }
        return there.first { $0.start == e.start && $0.title == e.title } ?? there.first { $0.seriesID != nil && $0.seriesID == e.seriesID }
    }

    /// The events were read again: the open event is the one the store has now. Gone (deleted on another device): it closes.
    func followOpenEvent() {
        guard !isWriting, let id = selectedEventID, edits.edited(id) == nil else { return }
        if let e = index.event(id: id) { opened = e; return }
        guard let e = opened, e.id == id else { return }      // not read yet
        // outside the loaded days, such as a search result: the store is asked
        let there = store.events(in: DateInterval(start: e.start, end: max(e.end, e.start.addingTimeInterval(1)))).first { $0.id == id }
        // moved elsewhere: this Mac's calendars name an event by its start
        let shown = DateInterval(start: visibleDays[0], end: math.addDays(visibleDays[visibleDays.count - 1], 1))
        let next = there ?? (e.isRecurring ? occurrence(like: e) : e.externalID.flatMap { x in index.events(in: shown).first { $0.externalID == x && $0.calendarID == e.calendarID } })
        if let next { stayOpen(as: next) } else { opened = nil; selectedEventID = nil }
    }

    func requestDeleteSelected() {
        guard let e = selectedEvent, isWritable(e) else { return }
        if isDraftOpen { throwAwayDraft(); return }
        if store.repeats(e) { deleteNotify = false; spanChoice = .this; overlay = .deleteRecurring(e.id); return }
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
            let text = deletedText(e)
            if span == .this { showToast(text, undo: true) } else { seriesToast(text) }
            return true
        } catch { showToast("Could not delete event"); return false }
    }

    /// After a change or delete of a series. Not every store can surely put it back as it was.
    func seriesToast(_ text: String) { showToast(edits.seriesCanBeUndone ? text : "\(text). This cannot be undone.", undo: edits.seriesCanBeUndone) }

    /// The store found out after a delete of a series that it cannot put it back: Undo goes, and the toast says so.
    func cannotUndo(_ change: UUID) {
        guard let e = edits.undoStack.drop(series: change) else { return }     // Undo was already asked for: the store answers that
        showToast("\(deletedText(e)). This cannot be undone.")
    }
    private func deletedText(_ e: CalendarEvent) -> String { "Deleted \u{201C}\(e.title.isEmpty ? "(No title)" : e.title)\u{201D}" }

    func undo() {
        flushPendingEdit()
        // The pill offering this undo goes at once, whether its button or Cmd-Z ran it.
        if toast?.undo == true { toast = nil }
        guard let change = edits.undoStack.pop() else { showToast("Nothing to undo"); return }
        var back: CalendarEvent?
        defer { wrote(back) }
        if case .discarded(let e) = change {
            settleDraft()
            guard draft == nil else { edits.undoStack.push(change); return }
            if !visibleDays.contains(where: { math.isSameDay($0, e.start) }) { go(to: e.start) }
            deselect()
            restoreDraft(e, was: e.id)
            return
        }
        do {
            var gone: CalendarEvent?
            if case .created(let e) = change, let now = event(id: e.id), EditSession.hasNewWords(now, since: e) { gone = now }
            back = try edits.takeBack(change) { event(id: $0) }
            if let back { selectedEventID = back.id }
            // a new event went, with what was written in it since: say so, and offer it back
            if let gone { if gone.isRecurring { seriesToast(deletedText(gone)) } else { showToast(deletedText(gone), undo: true) } }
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

    /// The store refused a new event after its draft was closed (Google answers later): it comes back as the draft, or with undo when
    /// another draft is open now. It opens when nothing else is open; else it waits as a block in the grid. The error toast says what happened.
    /// `tempID`: the id the saved event had until it was refused; text typed into it in the last 0.6 s comes along.
    func restoreDraft(_ e: CalendarEvent, was tempID: String) {
        // a copy's guests were held, not saved: the draft comes back without them, because a draft invites its guests when it is saved
        let held = edits.unsent.removeValue(forKey: tempID).map { u in var x = u.edited; x.attendees = u.base.attendees; return x }
        var d = (edits.pendingEdit?.event.id == tempID ? edits.takePending()?.event : nil) ?? held ?? e; d.id = e.id
        // another new event is being written: undo brings this one back
        guard draft == nil else {
            edits.undoStack.push(.discarded(d))
            after(0) { [weak self] in self?.showToast("\u{201C}\(d.title)\u{201D} was not saved. Undo opens it again", undo: true) }   // after the store's error
            return
        }
        if d.conferencing == GoogleMapping.newMeetLink { d.conferencing = ""; edits.newMeet.insert(d.id) }
        edits.draft = d
        if column == .agenda || selectedEventID == tempID { select(eventID: d.id) }
        reload()
    }

    /// ⌘Q: the last typed text and a draft with a title are saved, as clicking away would. False: the draft could not be saved.
    func prepareForQuit() -> Bool {
        commitFields()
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
        guard held != nil || ((buffersUpdates(before) || buffersUpdates(e)) && EditorRows.sharedChanged(before, e)) else { return false }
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
        let span = edits.spanToSend(id, span)
        do {
            try edits.send(id, span: span, notify: notify) { [weak self] why in
                guard let self else { return }
                if let why { self.showToast("\(why.hasSuffix(".") ? String(why.dropLast()) : why). Your changes are kept.") }
                self.storeChanged()
                guard why == nil else { return }
                let text = notify ? "Update sent" : "Saved without sending"
                if span == .this { self.showToast(text) } else { self.seriesToast(text) }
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
            do {
                isWriting = true; defer { isWriting = false }
                let saved = try edits.update(r.edited, base: r.base, span: span)
                storeChanged(near: r.edited)
                keepOpen(saved, for: r.edited)
                seriesToast(span == .all ? "All events changed" : "This and following events changed")
            } catch { showToast((error as? LocalizedError)?.errorDescription ?? "Could not save event"); storeChanged() }
        }
    }
}
