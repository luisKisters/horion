import AppKit
import HorionKit

/// Duplicate, copy, cut and paste. A copy is one new event: no series, my answer yes, its own Meet link. Nobody is emailed: the
/// guests of the original wait in the copy as a change that is not sent yet, so the panel asks "Send update" or "Save without sending".
extension AppModel {
    /// The event to paste. Nil when something else was copied since, here or in another app.
    var copiedEvent: CalendarEvent? {
        guard let c = panelState.copied else { return nil }
        return c.change == nil || c.change == NSPasteboard.general.changeCount ? c.event : nil
    }

    /// ⌘C: Horion keeps the event; other apps get it as text.
    @discardableResult
    func copyEvent(_ e: CalendarEvent? = nil) -> Bool {
        guard let e = e ?? selectedEvent else { return false }
        copyToPasteboard([title(e), chromeDay(e.start) + (e.isAllDay ? "" : ", \(fmt.timeRange(e.start, e.end))"), e.location].filter { !$0.isEmpty }.joined(separator: "\n"))
        panelState.copied = .init(event: e, change: opensOutside ? NSPasteboard.general.changeCount : nil)
        showToast("Copied \(quoted(e))")
        return true
    }

    /// ⌘X: copied, then deleted as ⌫ does it (a series and an event with guests still ask).
    @discardableResult
    func cutEvent(_ e: CalendarEvent? = nil) -> Bool {
        guard let e = e ?? selectedEvent else { return false }
        guard isWritable(e) else { showToast("This calendar is read-only"); return true }
        copyEvent(e)
        deleteEvent(e)
        return true
    }

    /// Asks first, like ⌫. An event outside the loaded days (a search result) is opened first.
    func deleteEvent(_ e: CalendarEvent) {
        if event(id: e.id) == nil { panelOpen(e) } else if selectedEventID != e.id { select(eventID: e.id) }
        requestDeleteSelected()
    }

    /// Where a new event goes: the default of Settings, the store's, else the first calendar I may write to.
    var newEventCalendarID: String? {
        let mine = store.allCalendars.filter(\.isWritable).map(\.id)
        return [settings.defaultCalendarID, store.defaultCalendarID].compactMap { $0 }.first(where: mine.contains) ?? mine.first
    }

    /// ⌘V. `slot`: where a right-click asked for it. Without one: the cursor, else the event's own time on its day or, when that
    /// is not on screen, on the same weekday of the days that are.
    @discardableResult
    func pasteEvent(at slot: Date? = nil) -> Bool {
        guard let e = copiedEvent else { showToast("No copied event"); return true }
        // in month view the cursor is a day: the event keeps its time
        let cursor = visibleCursor.map { math.date(on: $0.day, minutes: viewMode == .month ? math.minutesSinceMidnight(e.start) : $0.start) }
        if let at = slot ?? cursor { makeCopy(of: e, at: at, verb: "Pasted"); return true }
        let days = viewMode == .month ? visibleDays.filter { math.isSameMonth($0, visibleStart) } : visibleDays
        let weekday = { (d: Date) in self.math.calendar.component(.weekday, from: d) }
        let day = days.first { math.isSameDay($0, e.start) } ?? days.first { weekday($0) == weekday(e.start) } ?? days.first ?? now
        makeCopy(of: e, at: math.date(on: day, minutes: math.minutesSinceMidnight(e.start)), verb: "Pasted")
        return true
    }

    /// ⌘D: the same event again at the same time, selected, so ⌥ arrows or a drag move it on.
    @discardableResult
    func duplicateEvent(_ e: CalendarEvent? = nil) -> Bool {
        guard let e = e ?? selectedEvent else { return false }
        if isDraftOpen { return true }      // not saved yet: there is nothing to duplicate
        makeCopy(of: e, at: e.start, verb: "Duplicated")
        return true
    }

    /// The new event for a copy of `e` that starts at `start`, and the guests it still has to invite.
    func copyParts(of e: CalendarEvent, at start: Date) -> (event: CalendarEvent, guests: [Attendee])? {
        guard let target = isWritable(e) ? e.calendarID : newEventCalendarID else { return nil }
        let from = e.isAllDay ? math.startOfDay(start) : start
        let end = e.isAllDay ? math.addDays(from, max(1, math.daysBetween(e.start, e.end))) : from.addingTimeInterval(e.end.timeIntervalSince(e.start))
        var c = CalendarEvent(calendarID: target, title: e.title, start: from, end: end, isAllDay: e.isAllDay, location: e.location, notes: MeetNotes.visible(e.notes).text,
                              conferencing: e.conferencing, reminders: e.reminders, availability: e.availability, visibility: e.visibility, timeZoneID: e.timeZoneID, colorHex: e.colorHex)
        // a Meet link belongs to its event; another service's link can be used again
        if CallLink.parse(conferencing: e.conferencing)?.kind == .meet { c.conferencing = store.canCreateMeetLinks(calendarID: target) ? newMeetLink(c) : "" }
        guard store.canEditParticipants(calendarID: target), store.canSendUpdates(calendarID: target), let me = e.attendees.first(where: \.isMe) else { return (c, []) }
        let others = e.attendees.filter { !$0.isMe }.map { Attendee(email: $0.email, name: $0.name, isOptional: $0.isOptional) }
        return (c, others.isEmpty ? [] : [Attendee(email: me.email, name: me.name, isOrganizer: true, isMe: true, status: .confirmed)] + others)
    }

    func makeCopy(of e: CalendarEvent, at start: Date, verb: String) {
        flushPendingEdit(); settleDraft()
        guard draft == nil else { return }      // its save failed: it stays
        guard let (event, guests) = copyParts(of: e, at: start) else { showToast("There is no calendar to save a copy in"); return }
        let saved: CalendarEvent
        do { saved = try store.create(event, notify: false) } catch {
            Log.error(.ui, "copy event failed", .id(e.id), .error(error)); showToast((error as? LocalizedError)?.errorDescription ?? "Could not copy the event"); return
        }
        undoStack.push(.created(saved))
        storeChanged()
        panelOpen(saved)
        if !guests.isEmpty { var held = saved; held.attendees = guests; _ = holdUnsent(before: saved, after: held) }
        showToast(guests.isEmpty ? "\(verb) \(quoted(e))" : "\(verb) \(quoted(e)). Its guests are not invited yet.", undo: true)
    }

    private func title(_ e: CalendarEvent) -> String { e.title.isEmpty ? "(No title)" : e.title }
    private func quoted(_ e: CalendarEvent) -> String { "\u{201C}\(title(e))\u{201D}" }
}

extension UnsentEdit {
    /// A copy with a new Meet link: once Google made the link, the held change has it too. True: it changed.
    mutating func followMeetLink(_ stored: CalendarEvent?) -> Bool {
        guard edited.conferencing == GoogleMapping.newMeetLink, base.conferencing == edited.conferencing, let link = stored?.conferencing, link != base.conferencing else { return false }
        base.conferencing = link; edited.conferencing = link
        return true
    }
}

extension AppModel {
    /// The stored event changed while edits of it are held (a rule read later or changed elsewhere, a Meet link that Google made):
    /// the held copy follows, so Send update does not write the old value back. What the user changed stays.
    func heldEditsFollowTheStore() {
        for (id, var u) in panelState.unsent {
            let stored = index.event(id: id)
            var follows = u.followMeetLink(stored)
            if u.base.recurrence == u.edited.recurrence, let r = stored?.recurrence, r != u.base.recurrence {
                u.base.recurrence = r; u.edited.recurrence = r; follows = true
            }
            if follows { panelState.unsent[id] = u }
        }
    }
}

// MARK: The right-click menu

/// One row of a right-click menu. `key`: the shortcut it shows, with ⌘ when it is a letter.
struct GridMenuItem {
    var title: String
    var key: String?
    /// A line above it.
    var starts = false
    var run: @MainActor () -> Void
}

extension AppModel {
    /// The time grid's menu at a point of its content.
    func gridMenu(at p: CGPoint) -> [GridMenuItem] {
        switch hitTest(p) {
        case .event(let id, _, _, _, _)?: return event(id: id).map(clickMenu) ?? []
        case .empty(let d, let m)?:
            guard visibleDays.indices.contains(d) else { return [] }
            return emptyMenu(at: math.date(on: visibleDays[d], minutes: min(1410, Int(m) / 30 * 30)))
        case nil: return []
        }
    }

    /// On the calendar a right-click selects the event, as a click does (in the column that would replace the list under the menu).
    func clickMenu(_ e: CalendarEvent) -> [GridMenuItem] { select(eventID: e.id); return eventMenu(e) }

    func eventMenu(_ e: CalendarEvent) -> [GridMenuItem] {
        let e = event(id: e.id) ?? e      // with held changes
        if e.id == draftEventID { return [GridMenuItem(title: "Discard") { [weak self] in self?.discardDraft() }] }
        var out: [GridMenuItem] = []
        if canRespond(e), !e.iAmOrganizer, isWritable(e), e.attendees.contains(where: \.isMe) {
            for (s, t) in [(ResponseStatus.confirmed, "Yes"), (.tentative, "Maybe"), (.declined, "No")] where s != e.status {
                out.append(GridMenuItem(title: "Going: \(t)") { [weak self] in self?.setReply(s, eventID: e.id, far: e) })
            }
        }
        if let call = CallLink.parse(e) { out.append(GridMenuItem(title: "Join \(call.name)", starts: !out.isEmpty) { [weak self] in self?.joinCall(e) }) }
        out.append(GridMenuItem(title: "Duplicate", key: "d", starts: !out.isEmpty) { [weak self] in self?.duplicateEvent(e) })
        out.append(GridMenuItem(title: "Copy", key: "c") { [weak self] in self?.copyEvent(e) })
        if isWritable(e) {
            out.append(GridMenuItem(title: "Cut", key: "x") { [weak self] in self?.cutEvent(e) })
            out.append(GridMenuItem(title: "Delete", key: "\u{8}", starts: true) { [weak self] in self?.deleteEvent(e) })
        }
        return out
    }

    /// Right-click on empty time. `slot`: the time under the pointer, or the day (`allDay`).
    func emptyMenu(at slot: Date, allDay: Bool = false) -> [GridMenuItem] {
        var out = [GridMenuItem(title: allDay ? "New all-day event" : "New event at \(fmt.time(slot))") { [weak self] in
            guard let self else { return }
            if allDay { self.createAllDay(on: slot) } else { self.createEvent(start: slot, end: slot.addingTimeInterval(Double(self.settings.defaultDurationMinutes) * 60)) }
        }]
        if let c = copiedEvent {
            // a day has no time of its own: the event keeps its time of day
            let at = allDay ? math.date(on: slot, minutes: math.minutesSinceMidnight(c.start)) : slot
            out.append(GridMenuItem(title: "Paste \u{201C}\(title(c).prefix(40))\u{201D}", key: "v", starts: true) { [weak self] in self?.pasteEvent(at: at) })
        }
        return out
    }
}
