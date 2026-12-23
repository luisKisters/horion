import Foundation
import AppKit
import HorionKit

/// View state of the PANEL area (RightPanelView, RootView). Stored on `AppModel.panelState`.
struct PanelState: Equatable {
    /// Today column: what runs now, what comes next, the rest of the day. Rebuilt with `refreshUpcoming`.
    var today = PanelToday()
    /// The copied event (⌘C) and the pasteboard's change count then; nil in runs without a pasteboard.
    struct Copied: Equatable { var event: CalendarEvent; var change: Int? }
    var copied: Copied?
    /// Counts up when the column shows something else. The panel is drawn anew then, but not when its event only gets another id.
    var visit = 0
    /// The title was edited since the last focus request: later focus nudges must not select what was typed.
    var titleTyped = false
    /// The day and time that Esc refused: not offered again while the title still says the same.
    var droppedOffer: TitleReading.When?
    /// The open occurrence of a series as it was before its words, colour or reminders were changed (`commitWords`).
    var seriesBase: CalendarEvent?
    /// The focused button of the two dialogs about guests (`PanelGuestMail`).
    var guestChoice = GuestChoice.quiet
    /// The new event waits for its guests' answer: when the question goes, the event comes back.
    var inviteAsked = false
}

/// app-views.js `upNext`: today's timed events that are not declined, by start.
struct PanelToday: Equatable {
    /// What runs now: the one that started last on the card, as in the menu bar; the others (also short ones, and those of a day or
    /// more) as rows under it.
    var live: CalendarEvent?
    var alsoLive: [CalendarEvent] = []
    var next: CalendarEvent?
    /// Today's all-day events: first what I said yes to, then what blocks the day, then the shorter one (a birthday before a trip).
    var allDay: [CalendarEvent] = []
    var later: [CalendarEvent] = []
    var tomorrow: [CalendarEvent] = []

    static func build(_ events: [CalendarEvent], now: Date, math: CalendarMath) -> PanelToday {
        // Today's events, and one that started before today and still runs.
        let list = events.filter { !$0.isAllDay && $0.status != .declined && (math.isSameDay($0.start, now) || $0.start <= now && $0.end > now) }
            .sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        // The cards skip short items (15 min or less: reminders, tasks); a short meeting has a call or guests.
        let short = { (e: CalendarEvent) in e.end.timeIntervalSince(e.start) <= 15 * 60 && CallLink.parse(e) == nil && !EditorRows.hasGuests(e) }
        let rest = list.filter { $0.start > now }
        let next = rest.first { !short($0) }
        let allDay = events.filter { $0.isAllDay && $0.status != .declined && $0.start <= now && $0.end > now }.sorted { a, b in
            let rank = { (e: CalendarEvent) in (e.myReply == .needsAction ? 1 : 0, e.availability == .busy ? 0 : 1, math.daysBetween(e.start, e.end), e.title) }
            return rank(a) < rank(b)
        }
        let day = math.addDays(math.startOfDay(now), 1)
        let tomorrow = events.filter { !$0.isAllDay && $0.status != .declined && math.isSameDay($0.start, day) }.sorted { $0.start < $1.start }
        let running = list.filter { $0.start <= now && $0.end > now }
        let live = running.last { !short($0) && $0.end.timeIntervalSince($0.start) < 86400 }
        return PanelToday(live: live, alsoLive: running.filter { $0 != live }, next: next, allDay: allDay, later: rest.filter { $0 != next }, tomorrow: tomorrow)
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
        return RecurrenceDescriber.describe(r, start: e.start, fmt: fmt)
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

/// Event edits from the panel, and the Today column.
extension AppModel {
    var isDraftOpen: Bool { draft != nil && draft?.id == selectedEventID }

    func refreshPanelToday(_ events: [CalendarEvent]) {
        let t = PanelToday.build(events, now: now, math: math)
        if t != panelState.today { panelState.today = t }
    }

    /// Close × of the panel.
    func closePanel() { if isDraftOpen { throwAwayDraft() } else { deselect() } }

    /// Opens an event from the Today column; the grid follows when it shows another period.
    func panelOpen(_ e: CalendarEvent) {
        // a trip that began last week stays where it is seen now
        if !visibleDays.contains(where: { math.isSameDay($0, e.start) || e.isAllDay && $0 >= e.start && $0 < e.end }) {
            showWeekend(of: e.start)
            if !visibleDays.contains(where: { math.isSameDay($0, e.start) }) { go(to: e.start) }
        }
        select(eventID: e.id)
        scrollToHourTick += 1
    }

    /// Start keeps the length, also over midnight.
    func setSelectedStart(_ minutes: Int) {
        updateSelected { ev in
            let len = ev.end.timeIntervalSince(ev.start)
            ev.start = math.date(on: ev.start, minutes: min(minutes, 1440 - 15))
            ev.end = ev.start.addingTimeInterval(len)
        }
    }

    /// What an end time in the panel means. An event of a day or more keeps the day it ends on; else it is the first such time after
    /// the start, from an event inside one day into the next only up to 12 hours (22:00 to 02:00): more is a slip (nil).
    /// `minutes`: over 1440 is the next day already (the end list).
    func endDate(_ e: CalendarEvent, _ minutes: Int) -> Date? {
        let from = math.minutesSinceMidnight(e.start), last = lastDay(e), next = minutes < from ? minutes + 1440 : minutes
        if last.isLong { let end = math.date(on: last.day, minutes: minutes == 0 ? 1440 : minutes); return end > e.start ? end : nil }
        guard next > from, next <= 1440 || last.day > e.start || next - from <= 12 * 60 else { return nil }
        return math.date(on: e.start, minutes: next)
    }

    /// The day an event ends on (24:00 belongs to it), and whether it lasts a day or more.
    func lastDay(_ e: CalendarEvent) -> (day: Date, isLong: Bool) {
        let day = math.startOfDay(max(e.start, e.end.addingTimeInterval(-1))), days = math.daysBetween(e.start, day)
        return (day, days > 1 || days == 1 && e.end >= math.date(on: day, minutes: math.minutesSinceMidnight(e.start)))
    }

    /// False: refused (`endDate`).
    func setSelectedEnd(_ minutes: Int) -> Bool {
        guard let end = selectedEvent.flatMap({ endDate($0, minutes) }) else { return false }
        updateSelected { $0.end = end }
        return true
    }

    /// Moves the event to another day, times unchanged. Returns false when the text is not a date.
    func setSelectedDay(_ text: String) -> Bool {
        guard let e = selectedEvent, let d = typedDay(text, .datePicker, e) else { return false }
        setSelectedDate(d)
        return true
    }

    /// The last day of an all-day event, as typed. Returns false when the text is not a date, or a day before the first one.
    func setSelectedLastDay(_ text: String) -> Bool {
        selectedEvent.flatMap { typedDay(text, .lastDay, $0) }.map(setSelectedLastDay) ?? false
    }

    /// The day a date field's text means, for the field and for the small month under it.
    func typedDay(_ text: String, _ m: PanelMenu, _ e: CalendarEvent) -> Date? {
        // as the last day "fri" is the Friday after the first day, not after today
        let weekday = text.range(of: #"^\s*(mon|tue|wed|thu|fri|sat|sun|die|mit|don|fre|sam|son)\p{L}*\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil
        return PanelText.parseDay(text, now: m == .lastDay && weekday ? e.start : now, event: e.start, math: math)
    }

    /// The first day stays. The end is the midnight after the last day.
    func setSelectedLastDay(_ d: Date) -> Bool {
        guard let e = selectedEvent, e.isAllDay, math.daysBetween(e.start, d) >= 0 else { return false }
        updateSelected { $0.end = math.addDays(math.startOfDay(d), 1) }
        return true
    }

    /// Moves the event to the day of `d`, times unchanged (the date picker).
    func setSelectedDate(_ d: Date) {
        guard let e = selectedEvent else { return }
        let delta = math.daysBetween(e.start, d)
        if delta != 0 { updateSelected { $0.start = math.addDays($0.start, delta); $0.end = math.addDays($0.end, delta) } }
        followDraft(to: d)
    }

    /// The grid goes to the day without settling the draft.
    func followDraft(to d: Date) {
        showWeekend(of: d)
        if !visibleDays.contains(where: { math.isSameDay($0, d) }) { go(to: d, settling: false) }
    }

    /// A new event that still has its calendar's defaults keeps them when it becomes all-day or moves to another calendar.
    func followDefaults(from old: CalendarEvent, to e: inout CalendarEvent) {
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
        if on { edits.timedBefore[e.id] = DateInterval(start: e.start, end: e.end) }
        let before = edits.timedBefore[e.id]
        updateSelected { ev in
            ev.isAllDay = on
            let day = math.startOfDay(ev.start)
            // a night (22:00 to 02:00) is one day
            let was = lastDay(e)
            if on { ev.start = day; ev.end = math.addDays(was.isLong ? was.day : day, 1) }
            else if let before, before.duration > 0 {
                let shift = math.daysBetween(before.start, day)
                ev.start = math.addDays(before.start, shift); ev.end = math.addDays(before.end, shift)
                // days added or taken away since stay so
                if was.day > day || lastDay(ev).isLong {
                    let minutes = math.minutesSinceMidnight(before.end)
                    ev.end = math.date(on: was.day, minutes: minutes == 0 ? 1440 : minutes)
                    if ev.end <= ev.start { ev.end = ev.start.addingTimeInterval(Double(settings.defaultDurationMinutes) * 60) }
                }
            } else {
                ev.start = math.date(on: day, minutes: 9 * 60); ev.end = ev.start.addingTimeInterval(Double(settings.defaultDurationMinutes) * 60)
            }
            followDefaults(from: e, to: &ev)
        }
    }

    func addGuest(_ name: String) {
        let v = name.trimmingCharacters(in: .whitespaces)
        guard let new = Attendee.parse(v) else { return }
        updateSelected { e in if new.email.isEmpty || !e.attendees.contains(where: { $0.email.lowercased() == new.email.lowercased() }) { e.attendees.append(new) } }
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
        let t = panelState.today
        // what runs for a day or more comes last
        let long = { (e: CalendarEvent) in e.end.timeIntervalSince(e.start) >= 86400 }
        return ([t.live] + t.alsoLive.reversed().filter { !long($0) } + [t.next] + t.alsoLive.filter(long)).compactMap { $0 }.first { CallLink.parse($0) != nil }
    }

    /// Only this event's Join button shows ⌘J.
    func hasJoinKey(_ e: CalendarEvent) -> Bool { leadCallEvent?.id == e.id }

    /// ⌘J (the hint on the right column's Join buttons): the call of the running event, else of the next one.
    /// False (key not consumed) when neither has a call.
    @discardableResult
    func joinLeadCall() -> Bool {
        guard let e = leadCallEvent else { return false }
        joinCall(e)
        return true
    }
}
