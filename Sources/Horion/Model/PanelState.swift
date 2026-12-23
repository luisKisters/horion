import Foundation
import AppKit
import HorionKit

/// View state of the PANEL area (RightPanelView, RootView). Stored on `AppModel.panelState`.
struct PanelState: Equatable {
    /// Today column: what runs now, what comes next, the rest of the day. Rebuilt with `refreshUpcoming`.
    var today = PanelToday()
    /// Changes to events with guests that are not sent yet, by event id (v4 Phase 7b, `PanelV4State.swift`).
    var unsent: [String: UnsentEdit] = [:]
    /// Held changes on the way to the store: a second Send waits for the answer.
    var sending: Set<String> = []
    /// New events whose Google Meet link is made when they are saved.
    var newMeet: Set<String> = []
    /// Times an event had before it was made all-day, so switching back restores them.
    var timedBefore: [String: DateInterval] = [:]
    /// The copied event (⌘C) and the pasteboard's change count then; nil in runs without a pasteboard.
    struct Copied: Equatable { var event: CalendarEvent; var change: Int? }
    var copied: Copied?
    /// The title was edited since the last focus request: later focus nudges must not select what was typed.
    var titleTyped = false
    /// The focused button of the two dialogs about guests (`PanelGuestMail`).
    var guestChoice = GuestChoice.quiet
    /// The new event waits for its guests' answer: when the question goes, the event comes back.
    var inviteAsked = false
}

/// app-views.js `upNext`: today's timed events that are not declined, by start.
struct PanelToday: Equatable {
    var live: CalendarEvent?
    var next: CalendarEvent?
    var later: [CalendarEvent] = []
    var tomorrow: [CalendarEvent] = []

    static func build(_ events: [CalendarEvent], now: Date, math: CalendarMath) -> PanelToday {
        // Today's events, and one that started before today and still runs.
        let list = events.filter { !$0.isAllDay && $0.status != .declined && (math.isSameDay($0.start, now) || $0.start <= now && $0.end > now) }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        // The cards skip short items (15 min or less: reminders, tasks), as the mockup's `todayCol` does; they stay in Later.
        let short = { (e: CalendarEvent) in e.end.timeIntervalSince(e.start) <= 15 * 60 }
        let rest = list.filter { $0.start > now }
        let next = rest.first { !short($0) }
        let day = math.addDays(math.startOfDay(now), 1)
        let tomorrow = events.filter { !$0.isAllDay && $0.status != .declined && math.isSameDay($0.start, day) }.sorted { $0.start < $1.start }
        return PanelToday(live: list.first { !short($0) && $0.start <= now && $0.end > now }, next: next, later: rest.filter { $0 != next }, tomorrow: tomorrow)
    }
}

/// Texts of the panel, as the mockup writes them (data.js `fmtDay`, `dur`, app-views.js `inMin`).
enum PanelText {
    /// "Tue 29 Sep"
    static func day(_ d: Date, _ fmt: Fmt) -> String { "\(fmt.weekdayShort(d)) \(fmt.math.day(d)) \(fmt.monthShort(d))" }
    /// "1h 30m", "45m", "2h"
    static func duration(_ minutes: Int) -> String {
        let h = max(0, minutes) / 60, m = max(0, minutes) % 60
        return h > 0 && m > 0 ? "\(h)h \(m)m" : h > 0 ? "\(h)h" : "\(m)m"
    }
    /// "in 12 min", "in 2h 5m"
    static func until(_ minutes: Int) -> String { minutes < 60 ? "in \(max(0, minutes)) min" : "in \(duration(minutes))" }
    /// The answer to "Going?" as the segmented control names it.
    static func response(_ s: ResponseStatus) -> String {
        switch s {
        case .confirmed: "Yes"
        case .tentative: "Maybe"
        case .declined: "No"
        case .needsAction: "No reply"
        }
    }
    /// "Weekly on Tue", "Every weekday", "Every day"
    static func repeats(_ e: CalendarEvent, _ fmt: Fmt) -> String? {
        guard let r = e.recurrence else { return e.seriesID != nil ? "Repeats" : nil }
        if !r.isHeld { return "Custom rule" }
        if r.interval == 1 && r.until == nil {
            switch r.frequency {
            case .daily: return "Every day"
            case .weekly:
                let days = r.weekdays.isEmpty ? [fmt.math.calendar.component(.weekday, from: e.start)] : r.weekdays
                if Set(days) == [2, 3, 4, 5, 6] { return "Every weekday" }
                if days.count == 7 { return "Every day" }
                let fw = fmt.math.calendar.firstWeekday
                return "Weekly on " + days.sorted { ($0 - fw + 7) % 7 < ($1 - fw + 7) % 7 }.map { Fmt.weekdayShort[$0 - 1] }.joined(separator: ", ")
            default: break
            }
        }
        return RecurrenceDescriber.describe(r, start: e.start, fmt: fmt).full
    }
    /// First line of a location, for one-line places ("Halden College, North Campus").
    static func place(_ location: String) -> String? {
        let first = location.split(whereSeparator: \.isNewline).first.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ", ").union(.whitespaces)) }
        return first?.isEmpty == false ? first : nil
    }
    /// The date field takes words ("fri", "oct 12") and its own text back ("Tue 29 Sep"). Words count from today;
    /// a date typed without a year keeps the event's year ("13 Jan" on a January event does not jump to next year).
    static func parseDay(_ raw: String, now: Date, event: Date, math: CalendarMath) -> Date? {
        let s = raw.trimmingCharacters(in: .whitespaces)
        let bare = s.replacingOccurrences(of: #"^[A-Za-z]+,? (?=\d)"#, with: "", options: .regularExpression)     // "Tue 29 Sep" -> "29 Sep"
        func parse(_ from: Date) -> Date? { GoToDateParser.parse(s, now: from, math: math) ?? GoToDateParser.parse(bare, now: from, math: math) }
        guard let d = parse(now) else { return nil }
        if let near = parse(event), math.year(near) != math.year(d),
           math.calendar.dateComponents([.month, .day], from: near) == math.calendar.dateComponents([.month, .day], from: d) { return near }
        return d
    }
    /// A pasted video link: "https://…" or "host.tld/…" (stored with https). Nil for anything that is not a web address.
    static func videoLink(_ raw: String) -> String? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty, !s.contains(where: \.isWhitespace) else { return nil }
        guard let u = URL(string: s.contains("://") ? s : "https://" + s), let scheme = u.scheme?.lowercased(),
              scheme == "https" || scheme == "http", let host = u.host(), host.contains("."), !host.hasPrefix("."), !host.hasSuffix(".") else { return nil }
        return u.absoluteString
    }
}

/// Event edits from the panel, the draft's save and discard, and the Today column.
extension AppModel {
    var isDraftOpen: Bool { draft != nil && draft?.id == selectedEventID }

    func refreshPanelToday(_ events: [CalendarEvent]) {
        let t = PanelToday.build(events, now: now, math: math)
        if t != panelState.today { panelState.today = t }
    }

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
        if panelState.newMeet.contains(d.id) { d.conferencing = newMeetLink(d) }
        // saved first, closed second: a failed save keeps the draft with all that was typed, to try again
        let saved: CalendarEvent
        do { saved = try store.create(d, notify: notify) } catch {
            Log.error(.ui, "save new event failed", .id(d.id), .error(error))
            showToast("\((error as? LocalizedError)?.errorDescription ?? "Could not save event"). Your changes are kept.")
            return
        }
        let open = isDraftOpen
        closeDraft()
        undoStack.push(.created(saved))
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
        draft = nil
        panelState.inviteAsked = false
        panelState.newMeet.remove(d.id)
        panelMenus.open = nil
        panelState.timedBefore[d.id] = nil
        titleFocusPending = false
        if selectedEventID == d.id { selectedEventID = nil }
    }

    /// The store refused a new event after its draft was closed (Google answers later): it comes back as the draft, unless another
    /// draft is open now. It opens when nothing else is open; else it waits as a block in the grid. The error toast says what happened.
    /// `tempID`: the id the saved event had until it was refused; text typed into it in the last 0.6 s comes along.
    func restoreDraft(_ e: CalendarEvent, was tempID: String) {
        // a copy's guests were held, not saved: the draft comes back without them, because a draft invites its guests when it is saved
        let held = panelState.unsent.removeValue(forKey: tempID).map { u in var x = u.edited; x.attendees = u.base.attendees; return x }
        guard draft == nil else { return }
        var d = takePendingEdit(tempID) ?? held ?? e; d.id = e.id
        if d.conferencing == GoogleMapping.newMeetLink { d.conferencing = ""; panelState.newMeet.insert(d.id) }
        draft = d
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

    /// Close × of the panel.
    func closePanel() { if isDraftOpen { throwAwayDraft() } else { deselect() } }

    /// Opens an event from the Today column; the grid follows when it shows another period.
    func panelOpen(_ e: CalendarEvent) {
        showWeekend(of: e.start)
        if !visibleDays.contains(where: { math.isSameDay($0, e.start) }) { go(to: e.start) }
        select(eventID: e.id)
        scrollToHourTick += 1
    }

    /// Start keeps the length; the event stays inside its day.
    func setSelectedStart(_ minutes: Int) {
        updateSelected { ev in
            let len = ev.end.timeIntervalSince(ev.start)
            let day = math.startOfDay(ev.start)
            ev.start = math.date(on: day, minutes: min(minutes, 1440 - 15))
            ev.end = min(ev.start.addingTimeInterval(len), math.addDays(day, 1))
        }
    }

    /// An end at or before the start is refused (returns false).
    func setSelectedEnd(_ minutes: Int) -> Bool {
        guard let e = selectedEvent, minutes > math.minutesSinceMidnight(e.start) else { return false }
        updateSelected { $0.end = math.date(on: $0.start, minutes: minutes) }
        return true
    }

    /// Moves the event to another day, times unchanged. Returns false when the text is not a date.
    func setSelectedDay(_ text: String) -> Bool {
        guard let e = selectedEvent, let d = PanelText.parseDay(text, now: now, event: e.start, math: math) else { return false }
        setSelectedDate(d)
        return true
    }

    /// Moves the event to the day of `d`, times unchanged (the date picker).
    func setSelectedDate(_ d: Date) {
        guard let e = selectedEvent else { return }
        let delta = math.daysBetween(e.start, d)
        if delta != 0 { updateSelected { $0.start = math.addDays($0.start, delta); $0.end = math.addDays($0.end, delta) } }
        showWeekend(of: d)
        if !visibleDays.contains(where: { math.isSameDay($0, d) }) { go(to: d, settling: false) }
    }

    /// A new event that still has its calendar's defaults keeps them when it becomes all-day or moves to another calendar.
    private func followDefaults(from old: CalendarEvent, to e: inout CalendarEvent) {
        guard isDraftOpen else { return }
        if e.reminders == defaultReminders(old) { e.reminders = defaultReminders(e) }
        if e.availability == EditorRows.defaultAvailability(allDay: old.isAllDay) { e.availability = EditorRows.defaultAvailability(allDay: e.isAllDay) }
    }

    func defaultReminders(_ e: CalendarEvent) -> [Int] { store.defaultReminders(calendarID: e.calendarID, allDay: e.isAllDay) }

    func setSelectedCalendar(_ id: String) {
        updateSelected { e in let old = e; e.calendarID = id; followDefaults(from: old, to: &e) }
    }

    func setSelectedAllDay(_ on: Bool) {
        guard let e = selectedEvent, e.isAllDay != on else { return }
        if on { panelState.timedBefore[e.id] = DateInterval(start: e.start, end: e.end) }
        let before = panelState.timedBefore[e.id]
        updateSelected { ev in
            ev.isAllDay = on
            let day = math.startOfDay(ev.start)
            if on { ev.start = day; ev.end = math.addDays(day, 1) }
            else if let before, before.duration > 0 {
                let shift = math.daysBetween(before.start, day)
                ev.start = math.addDays(before.start, shift); ev.end = math.addDays(before.end, shift)
            } else {
                ev.start = math.date(on: day, minutes: 9 * 60); ev.end = ev.start.addingTimeInterval(Double(settings.defaultDurationMinutes) * 60)
            }
            followDefaults(from: e, to: &ev)
        }
    }

    func addGuest(_ name: String) {
        let v = name.trimmingCharacters(in: .whitespaces)
        guard !v.isEmpty else { return }
        updateSelected { $0.addGuest(v) }
    }

    /// The demo store makes up a Meet link and Google makes a real one; EventKit calendars take a pasted one (`setVideoLink`).
    var canInventVideoLink: Bool { selectedEvent.map { store.canCreateMeetLinks(calendarID: $0.calendarID) } ?? store.isDemo }

    /// Returns false when the text is not a web address.
    func setVideoLink(_ text: String) -> Bool {
        guard let link = PanelText.videoLink(text) else { return false }
        updateSelected { $0.conferencing = link }
        return true
    }

    /// Opens the event's call (`CallLink`: the conferencing field, else a call link in the notes or the location).
    /// A website is no call: it gets no Join.
    func joinCall(_ e: CalendarEvent) {
        guard let call = CallLink.parse(e) else { return }
        if options.isHeadless || options.noOpenLinks { meetingJoined(e); showToast("Opens \(call.name) in your browser"); return }
        // Only an opened call ends its notifications: if macOS cannot open it, Join stays to try again.
        if NSWorkspace.shared.open(call.url) { meetingJoined(e) }
    }

    /// The event ⌘J joins: the open event in the editor, else the running one, else the next one (the first with a call).
    var leadCallEvent: CalendarEvent? {
        if let e = selectedEvent { return CallLink.parse(e) != nil ? e : nil }
        return [panelState.today.live, panelState.today.next].compactMap { $0 }.first { CallLink.parse($0) != nil }
    }

    /// ⌘J (the hint on the right column's Join buttons): the call of the running event, else of the next one.
    /// False (key not consumed) when neither has a call.
    @discardableResult
    func joinLeadCall() -> Bool {
        guard let e = leadCallEvent else { return false }
        joinCall(e)
        return true
    }
}
