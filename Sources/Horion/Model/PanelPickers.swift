import Foundation
import HorionKit

/// The pickers that drop down from the panel's fields (Notion Calendar's level of function): a time list under the start and end
/// fields, a mini month under the date field. They open when the field takes the keyboard (click or Tab) and the field keeps it: typing still works and moves the list.
/// Up and Down move the list, Return picks the row (once the arrows moved it; before that Return commits what was typed), Esc closes
/// the list and leaves the field focused, Tab closes it and moves on. In the mini month Up and Down move a week; Left and Right move a
/// day once the arrows are in it (before that they move the caret); Page Up and Page Down move a month.
extension AppModel {
    /// The menus that hang under a text field and follow its typing.
    static let fieldPickers: Set<PanelMenu> = [.startTime, .endTime, .datePicker, .lastDay]

    func fieldPicker(_ f: PanelFocus) -> PanelMenu? {
        switch f {
        case .start: .startTime
        case .end: selectedEvent?.isAllDay == true ? .lastDay : .endTime
        case .date: .datePicker
        default: nil
        }
    }

    /// The field focused: its picker opens on the current value.
    func openFieldPicker(_ f: PanelFocus) {
        guard let m = fieldPicker(f), let e = selectedEvent, editorCanEdit(e) else { return }
        panelMenus.picking = false
        if m.isMonth {
            panelMenus.open = m
            showPickDay(m == .lastDay ? lastDay(e).day : math.startOfDay(e.start))
            return
        }
        guard !e.isAllDay else { return }
        panelMenus.open = m
        panelMenus.highlight = timeKey(TimeSlots.slot(for: currentMinutes(m, e), in: timeChoices(m)))
    }

    /// The field lost the keyboard: its picker closes.
    func closeFieldPicker(_ f: PanelFocus) {
        if let m = fieldPicker(f), panelMenus.open == m, panelMenus.stop != .allDay { closePanelMenu() }
    }

    // MARK: Times

    func timeChoices(_ m: PanelMenu) -> [Int] {
        guard let e = selectedEvent else { return [] }
        guard m == .endTime else { return TimeSlots.starts }
        return lastDay(e).isLong ? TimeSlots.starts.dropFirst() + [1440] : TimeSlots.ends(after: math.minutesSinceMidnight(e.start))
    }

    private func currentMinutes(_ m: PanelMenu, _ e: CalendarEvent) -> Int {
        if m == .endTime {
            let end = math.minutesSinceMidnight(e.end)
            return end == 0 || !lastDay(e).isLong && end <= math.minutesSinceMidnight(e.start) && e.end > e.start ? end + 1440 : end
        }
        return math.minutesSinceMidnight(e.start)
    }

    func timeKey(_ minutes: Int?) -> String? { minutes.map { "time:\($0)" } }

    var highlightedMinutes: Int? {
        guard let h = panelMenus.highlight, h.hasPrefix("time:") else { return nil }
        return Int(h.dropFirst(5))
    }

    /// "3 h 15 min" after an end time in the end list.
    func timeLength(_ endMinutes: Int) -> String? {
        guard let e = selectedEvent, let end = endDate(e, endMinutes) else { return nil }
        return PanelText.editorDuration(Int(end.timeIntervalSince(e.start) / 60))
    }

    /// A row clicked, or Return on the highlighted one.
    func pickTime(_ m: PanelMenu, _ minutes: Int) {
        switch m {
        case .startTime: setSelectedStart(minutes)
        case .endTime: _ = setSelectedEnd(minutes)
        default: return
        }
        closePanelMenu()
        panelMenus.picking = false
        panelMenus.pickTick += 1
    }

    // MARK: Date

    /// The All day switch is in the date's menu: the menu opens with it (Tab after the times, or a click on the length).
    func openAllDayPicker() {
        guard let e = selectedEvent else { return }
        blurTick += 1
        panelMenus.open = .datePicker
        panelMenus.picking = false
        showPickDay(math.startOfDay(e.start))
    }

    /// The mini month's day under the keyboard; the month follows it.
    func showPickDay(_ d: Date) {
        panelMenus.pickDay = d
        if panelMenus.pickMonth.map({ !math.isSameMonth($0, d) }) ?? true { panelMenus.pickMonth = math.startOfMonth(d) }
    }

    /// ‹ › in the mini month.
    func stepPickMonth(_ d: Int) {
        let m = math.addMonths(panelMenus.pickMonth ?? math.startOfMonth(selectedEvent?.start ?? now), d)
        panelMenus.pickMonth = math.startOfMonth(m)
    }

    /// A day clicked, or Return on the keyboard's day.
    func pickDate(_ d: Date) {
        if panelMenus.open != .lastDay { setSelectedDate(d) } else if !setSelectedLastDay(d) { return }
        closePanelMenu()
        panelMenus.picking = false
        panelMenus.pickTick += 1
    }

    private func handleDatePickerKey(_ k: KeyInput) -> Bool {
        typealias R = ShortcutResolver
        let day = panelMenus.pickDay ?? math.startOfDay(selectedEvent?.start ?? now)
        func move(_ n: Int) -> Bool { showPickDay(math.addDays(day, n)); panelMenus.picking = true; return true }
        switch k.keyCode {
        case R.keyDown: return move(7)
        case R.keyUp: return move(-7)
        // ← → always move days while the mini month is open (user pick after v21); Esc closes it to move the caret
        case R.keyLeft: return move(-1)
        case R.keyRight: return move(1)
        case Self.keyPageUp, Self.keyPageDown:
            showPickDay(math.addMonths(day, k.keyCode == Self.keyPageDown ? 1 : -1))
            panelMenus.picking = true
            return true
        case R.keyReturn, R.keyEnter:
            guard panelMenus.picking else { return false }
            pickDate(day)
            return true
        default: return false
        }
    }

    static let keyPageUp: UInt16 = 116
    static let keyPageDown: UInt16 = 121

    /// The field's text changed: the list follows it to the row of the typed time (the mini month to the typed day).
    func fieldPickerTyped(_ f: PanelFocus, _ text: String) {
        guard let m = fieldPicker(f), panelMenus.open == m else { return }
        panelMenus.picking = false
        if m.isMonth {
            if let e = selectedEvent, let d = PanelText.parseDay(text, now: now, event: e.start, math: math) { showPickDay(math.startOfDay(d)) }
            return
        }
        let list = timeChoices(m)
        // "02:00" after 22:00 is the row of the next morning
        if let t = TimeParser.parse(text), let s = TimeSlots.slot(for: list.contains(t + 1440) ? t + 1440 : t, in: list) { panelMenus.highlight = timeKey(s) }
    }

    /// Keys while a field's picker is open and its field has the keyboard. True when the key was used.
    func handleFieldPickerKey(_ k: KeyInput, menu m: PanelMenu) -> Bool {
        typealias R = ShortcutResolver
        guard !k.command && !k.control && !k.option else { return false }
        if k.keyCode == R.keyEscape { closePanelMenu(); panelMenus.picking = false; return true }
        if m.isMonth { return handleDatePickerKey(k) }
        switch k.keyCode {
        case R.keyDown, R.keyUp:
            let d = k.keyCode == R.keyDown ? 1 : -1
            panelMenus.highlight = timeKey(TimeSlots.move(highlightedMinutes, by: d, in: timeChoices(m)))
            panelMenus.picking = true
            return true
        case R.keyReturn, R.keyEnter:
            guard panelMenus.picking, let t = highlightedMinutes else { return false }
            pickTime(m, t)
            return true
        default:
            return false
        }
    }

    // MARK: Time zone

    /// Every zone at the event's start (offsets with daylight saving), searched by `zoneQuery`.
    var zoneChoices: [TimeZoneEntry] {
        guard let e = selectedEvent else { return [] }
        return TimeZoneList.filter(ZoneListCache.list(at: math.startOfDay(e.start)), panelMenus.zoneQuery)
    }

    /// The menu opens on the event's zone, the keyboard drives it either way.
    func openZonePicker(byKeyboard: Bool = false) {
        if panelMenus.open == .timeZone && !byKeyboard { closePanelMenu(); return }
        panelMenus.zoneQuery = ""
        panelMenus.stop = .timeZone
        openPanelMenuByKeyboard(.timeZone)
    }

    func zoneQueryChanged(_ q: String) {
        panelMenus.zoneQuery = q
        let keys = zoneChoices.map { "tz:\($0.id)" }
        if let h = panelMenus.highlight, keys.contains(h), q.isEmpty { return }
        panelMenus.highlight = keys.first
    }

    func setSelectedTimeZone(_ id: String) {
        guard TimeZone(identifier: id) != nil else { return }
        updateSelected { $0.timeZoneID = id }
    }
}

// MARK: Repeat

/// The Repeat menu (`PanelMenu.repeats`): the common rules for the event's start ("Weekly on Thu"), then the custom rule in three
/// rows that Left and Right (or their ‹ › buttons) change: every N, the unit, the end. The custom rows' rule is held while the
/// menu is open: Return or a click outside writes it once, Esc drops it.
extension AppModel {
    static let customRepeatKeys = ["rep:every", "rep:unit", "rep:until"]

    var repeatChoices: [PanelMenuChoice] {
        guard let e = selectedEvent else { return [] }
        let until = e.recurrence?.until, math = math
        return RepeatChoice.allCases.map { c in
            // staysOpen: `pickRepeat` drops the held custom rule before it closes the menu
            PanelMenuChoice(key: "rep:\(c.rawValue)", staysOpen: true) { [weak self] in
                self?.pickRepeat(RepeatRules.rule(c, start: e.start, math: math, until: c == .none ? nil : until))
            }
        } + Self.customRepeatKeys.map { PanelMenuChoice(key: $0) }      // Return closes the menu: the held rule is written
    }

    /// The row the menu opens on: the event's rule, or the custom rows.
    func repeatKey(_ e: CalendarEvent) -> String {
        if e.recurrence == nil && e.seriesID != nil { return "rep:every" }
        return RepeatRules.choice(of: e.recurrence, start: e.start, math: math).map { "rep:\($0.rawValue)" } ?? "rep:every"
    }

    func openRepeatMenu(byKeyboard: Bool = false) {
        if panelMenus.open == .repeats && !byKeyboard { closePanelMenu(); return }
        guard let e = selectedEvent, ruleEditable(e) else { return }
        blurTick += 1
        panelMenus.stop = EditorRows.rows(editorContext(e)).contains(.repeats) ? .repeats : .add(.repeats)
        openPanelMenuByKeyboard(.repeats)
    }

    /// Left and Right on a custom row (and its buttons): every N, the unit, the end.
    func stepCustomRepeat(_ key: String, by d: Int) {
        guard let e = selectedEvent else { return }
        let r: Recurrence
        switch key {
        case "rep:every": r = RepeatRules.stepInterval(e.recurrence, by: d, start: e.start, math: math)
        case "rep:unit": r = RepeatRules.stepFrequency(e.recurrence, by: d, start: e.start, math: math)
        case "rep:until": r = RepeatRules.stepUntil(e.recurrence, by: d, start: e.start, math: math)
        default: return
        }
        panelMenus.highlight = key
        guard editorCanEdit(e) else { return }
        edits.heldRule = (e.id, r)
    }

    /// A common rule from the menu: it replaces the custom rows' held rule, then the menu closes.
    func pickRepeat(_ r: Recurrence?) {
        edits.heldRule = nil
        closePanelMenu()
        setSelectedRecurrence(r)
    }

    /// The Repeat menu closed by Return or a click outside: the custom rows' rule is written onto the event as it is now (it may ask first).
    func writeHeldRule() {
        guard let h = edits.heldRule else { return }
        edits.heldRule = nil
        if let e = event(id: h.id) { writeRule(h.rule, of: e) }
    }

    func setSelectedRecurrence(_ r: Recurrence?) {
        guard let e = selectedEvent else { return }
        writeRule(r, of: e)
    }

    /// A series' occurrence whose rule the store has not read yet (Google keeps it on the series' main event). A held
    /// "Does not repeat" is not that: the held change's base says.
    func ruleNotLoaded(_ e: CalendarEvent) -> Bool {
        let stored = storedCopy(e)
        return stored.seriesID != nil && stored.recurrence == nil
    }

    /// The Repeat menu may change the rule (`CalendarEvent.ruleEditable`), judged on the stored copy: a held or asked "Does not
    /// repeat" can be changed again.
    func ruleEditable(_ e: CalendarEvent) -> Bool { storedCopy(e).ruleEditable }

    /// The event as the store has it, under a held change or the recurring-edit question.
    private func storedCopy(_ e: CalendarEvent) -> CalendarEvent {
        edits.unsent[e.id]?.base ?? edits.recurringEdit.flatMap { $0.edited.id == e.id ? $0.base : nil } ?? e
    }

    /// The Repeat row's text: nil ("Does not repeat") also for a series event whose new rule is "Does not repeat" (held or asked);
    /// "Repeats" only while the rule is not read yet.
    func repeatText(_ e: CalendarEvent) -> String? {
        e.recurrence == nil && !ruleNotLoaded(e) ? nil : PanelText.editorRepeats(e, fmt)
    }

    /// Writes a new rule. The event being created only keeps it. An event with guests holds it with its other changes until Send
    /// update. A repeating event with an occurrence before this one asks first (v21 `scope: ask`): All events, or This and following
    /// (the series ends the day before and a new one starts here).
    private func writeRule(_ r: Recurrence?, of before: CalendarEvent) {
        guard editorCanEdit(before), ruleEditable(before), before.recurrence != r else { return }
        var e = before
        // the series' skipped dates stay with the new rule
        e.recurrence = r.map { x in var x = x; if x.dates.isEmpty { x.dates = before.recurrence?.dates ?? [] }; return x }
        if draft?.id == e.id { edits.draft = e; reload(); return }
        if holdUnsent(before: before, after: e) { return }
        flushPendingEdit()
        if askRuleSpan(base: before, edited: e, notify: nil) { return }
        saveRecurrence(e, base: before, span: before.seriesID != nil ? .all : .this)
    }

    /// A new rule for a series with an occurrence before this one: the recurring-edit dialog asks All events or This and following.
    /// Returns false when nothing is asked. `notify`: the held change of an event with guests.
    func askRuleSpan(base: CalendarEvent, edited: CalendarEvent, notify: Bool?) -> Bool {
        guard base.recurrence != edited.recurrence, base.seriesID != nil, store.occurrence(of: base, after: false) != nil else { return false }
        closePanelMenu()
        edits.recurringEdit = RecurringEdit(base: base, edited: edited, old: nil, notify: notify, rule: true)
        spanChoice = .all
        overlay = .editRecurring(edited.id)
        return true
    }

    func saveRecurrence(_ e: CalendarEvent, base: CalendarEvent, span: EditSpan) {
        do {
            isWriting = true; defer { isWriting = false }
            let saved = try edits.update(e, base: base, span: span)
            storeChanged(near: saved)
            if selectedEventID == e.id { keepOpen(saved, for: e) }
            if span != .this { seriesToast("Repeat changed") }
        } catch { showToast("Could not save the repeat rule") }
    }

    /// The custom rows' texts: "Every 2", "weeks", "No end" / "Until 26 Feb 2027".
    func customRepeatTexts(_ e: CalendarEvent) -> (every: String, unit: String, until: String) {
        let r = e.recurrence ?? RepeatRules.rule(.weekly, start: e.start, math: math)!
        let unit: String = switch r.frequency { case .daily: "day"; case .weekly: "week"; case .monthly: "month"; case .yearly: "year" }
        return ("Every \(r.interval)", r.interval == 1 ? unit : unit + "s",
                r.until.map { "Until \(PanelText.day($0, fmt)) \(math.year($0))" } ?? "No end")
    }
}

// MARK: Guests

/// The guest field's suggestions by keyboard: Up and Down move a row (the first one is Return's until then), typing starts over.
extension AppModel {
    func guestKey(_ t: Teammate) -> String { "menu:guest:\(t.email)" }

    var highlightedGuest: Teammate? {
        guard panelMenus.open == .guests, let h = panelMenus.highlight else { return nil }
        return guestSuggestions(panelMenus.guestQuery).first { guestKey($0) == h }
    }

    /// Before a save, or before another event opens: what the fields have typed goes into the event first.
    func commitFields() {
        let p = panelMenus.pending
        panelMenus.pending = nil
        p?()
        settleGuestQuery()
    }

    /// The guest field is left: a whole address is added; a name nobody is known by cannot be invited, and that is said.
    func settleGuestQuery() {
        let q = panelMenus.guestQuery.trimmingCharacters(in: .whitespaces)
        panelMenus.guestQuery = ""
        if !q.isEmpty { inviteTyped(q) }
    }

    /// Adds the typed address. Text without one is refused with a word on why (returns false).
    @discardableResult
    func inviteTyped(_ q: String) -> Bool {
        let mail = Attendee.parse(q)?.email ?? ""
        guard mail.range(of: #"^[^@\s]+@[^@\s]+\.[^@\s]+$"#, options: .regularExpression) != nil else {
            showToast("\u{201C}\(q)\u{201D} was not invited: type an email address")
            return false
        }
        addGuest(q)
        return true
    }

    func guestQueryChanged(_ q: String) {
        panelMenus.guestQuery = q
        panelMenus.open = .guests
        panelMenus.highlight = nil
    }

    /// Up and Down in the guest field. True when used.
    func moveGuestHighlight(_ d: Int) -> Bool {
        let list = guestSuggestions(panelMenus.guestQuery)
        guard panelMenus.open == .guests, !list.isEmpty else { return false }
        let i = list.firstIndex { guestKey($0) == panelMenus.highlight }
        let n = i.map { min(max($0 + d, 0), list.count - 1) } ?? (d > 0 ? (list.count > 1 ? 1 : 0) : 0)
        panelMenus.highlight = guestKey(list[n])
        return true
    }

    /// The hint under an EventKit event's guests: Settings → Calendars, where a Google account (or the demo one) can be connected.
    func openAccountsForGuests() {
        services.settingsPage = .calendars
        overlay = .settings
    }
}

/// `TimeZoneList.all` names some 400 zones: made once per day it is asked for.
@MainActor
enum ZoneListCache {
    private static var day: Date?
    private static var cached: [TimeZoneEntry] = []
    static func list(at d: Date) -> [TimeZoneEntry] {
        if day != d { cached = TimeZoneList.all(at: d); day = d }
        return cached
    }
}
