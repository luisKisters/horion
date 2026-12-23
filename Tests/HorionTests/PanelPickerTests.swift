import Testing
import Foundation
import EventKit
import HorionKit
@testable import Horion

/// The panel's pickers (Notion Calendar's level of function), by mouse and by keyboard.
@MainActor
@Suite("Panel pickers")
struct PanelPickerTests {
    let r = KeyRouter()
    func key(_ m: AppModel, _ c: String, _ code: UInt16, shift: Bool = false, typing: Bool = false) -> Bool {
        r.handle(KeyInput(characters: c, keyCode: code, shift: shift), typing: typing, window: nil, model: m)
    }
    func open(_ m: AppModel) -> CalendarEvent {
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.editorCanEdit($0) && !$0.isAllDay && !$0.isRecurring && $0.attendees.isEmpty }!
        m.select(eventID: e.id)
        return e
    }
    /// What the editor does when a field takes the keyboard (the view calls it from its focus change).
    func focus(_ m: AppModel, _ f: PanelFocus) {
        m.focusPanelStop(f.stop)
        m.panelFieldFocusChanged(f)
    }

    /// A pick closes the list and the field keeps the keyboard: a click on that field opens it again.
    @Test func aClickOnTheFieldOpensItsListAgain() {
        let m = makeModelV4(), window = CGSize(width: 1000, height: 700)
        _ = open(m)
        focus(m, .date)
        m.panelMenus.frames[.datePicker] = CGRect(x: 800, y: 100, width: 60, height: 20)
        m.pickDate(m.math.addDays(m.now, 1))
        #expect(m.panelMenus.open == nil)
        PanelClickAway.pressed(at: CGPoint(x: 100, y: 590), in: window, model: m)
        #expect(m.panelMenus.open == nil, "a click elsewhere does not")
        PanelClickAway.pressed(at: CGPoint(x: 830, y: 590), in: window, model: m)
        #expect(m.panelMenus.open == .datePicker)
    }

    // MARK: Times

    @Test func timeSlots() {
        #expect(TimeSlots.starts.count == 96 && TimeSlots.starts.first == 0 && TimeSlots.starts.last == 1425)
        #expect(TimeSlots.ends(after: 570).first == 585 && TimeSlots.ends(after: 570).last == 1440)
        #expect(TimeSlots.ends(after: 22 * 60).last == 34 * 60, "an evening: 12 hours on, into the morning")
        #expect(TimeSlots.ends(after: 575).first == 585, "an odd start: the end list starts at the next step")
        #expect(TimeSlots.slot(for: 622, in: TimeSlots.starts) == 615)
        #expect(TimeSlots.move(615, by: -1, in: TimeSlots.starts) == 600)
        #expect(TimeSlots.move(0, by: -1, in: TimeSlots.starts) == 0, "the list does not wrap")
        #expect(TimeSlots.move(nil, by: 1, in: TimeSlots.starts) == 0)
    }

    @Test func startListOpensOnTheFieldAndPicksByKeyboard() {
        let m = makeModelV4()
        let e = open(m)
        let start = m.math.minutesSinceMidnight(e.start)
        focus(m, .start)
        #expect(m.panelMenus.open == .startTime)
        #expect(m.highlightedMinutes == TimeSlots.slot(for: start, in: TimeSlots.starts), "the list opens on the current time")
        #expect(!key(m, "\r", ShortcutResolver.keyReturn, typing: true), "before the arrows, Return is the field's (it commits the typed text)")
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true))
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true))
        let tick = m.panelMenus.pickTick
        #expect(key(m, "\r", ShortcutResolver.keyReturn, typing: true))
        let picked = TimeSlots.slot(for: start, in: TimeSlots.starts)! + 30
        #expect(m.math.minutesSinceMidnight(m.selectedEvent!.start) == picked)
        #expect(m.selectedEvent!.durationMinutes == e.durationMinutes, "a new start keeps the length")
        #expect(m.panelMenus.open == nil && m.panelMenus.pickTick == tick + 1 && m.panelMenus.stop == .start, "the field keeps the keyboard")
        // Down opens it again, Esc closes it and the field stays
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true) && m.panelMenus.open == .startTime)
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape, typing: true))
        #expect(m.panelMenus.open == nil && m.panelMenus.stop == .start && m.selectedEventID == e.id)
    }

    @Test func endListShowsLengthsAndFollowsTyping() {
        let m = makeModelV4()
        let e = open(m)
        focus(m, .end)
        #expect(m.panelMenus.open == .endTime)
        let start = m.math.minutesSinceMidnight(e.start)
        #expect(m.timeChoices(.endTime).first == (start / 15 + 1) * 15)
        #expect(m.timeLength(start + 180) == "3 h" && m.timeLength(start + 195) == "3 h 15 min" && m.timeLength(start + 45) == "45 min")
        m.fieldPickerTyped(.end, "2210")
        #expect(m.highlightedMinutes == 22 * 60 + 0)
        m.fieldPickerTyped(.end, "22:20")
        #expect(m.highlightedMinutes == 22 * 60 + 15, "a typed time between steps shows the step before it")
        // a click on a row
        m.pickTime(.endTime, 23 * 60)
        #expect(m.math.minutesSinceMidnight(m.selectedEvent!.end) == 23 * 60 && m.panelMenus.open == nil)
    }

    @Test func tabClosesTheListAndMovesOn() {
        let m = makeModelV4()
        _ = open(m)
        focus(m, .start)
        #expect(key(m, "\t", ShortcutResolver.keyTab, typing: true))
        #expect(m.panelMenus.open == nil && m.panelMenus.stop == .end)
    }

    // MARK: Date

    @Test func dateMiniMonthByKeyboard() {
        let m = makeModelV4()
        let e = open(m)
        let math = m.math
        focus(m, .date)
        #expect(m.panelMenus.open == .datePicker)
        #expect(m.panelMenus.pickDay == math.startOfDay(e.start) && m.panelMenus.pickMonth == math.startOfMonth(e.start))
        // ← → move days at once while the month is open; Esc closes it and they move the caret again
        #expect(key(m, "", ShortcutResolver.keyRight, typing: true) && m.panelMenus.pickDay == math.addDays(math.startOfDay(e.start), 1))
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape, typing: true) && m.panelMenus.open == nil)
        #expect(!key(m, "", ShortcutResolver.keyLeft, typing: true), "the month is closed: the caret moves")
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true) && m.panelMenus.open == .datePicker, "Down opens it again on the event's day")
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true) && key(m, "", ShortcutResolver.keyRight, typing: true))
        #expect(m.panelMenus.pickDay == math.addDays(math.startOfDay(e.start), 8))
        #expect(key(m, "", AppModel.keyPageDown, typing: true))
        #expect(m.panelMenus.pickMonth.map(math.month) == math.month(math.addDays(e.start, 8)) % 12 + 1, "Page Down: a month on, the month follows")
        #expect(key(m, "", AppModel.keyPageUp, typing: true))
        #expect(key(m, "\r", ShortcutResolver.keyReturn, typing: true))
        let picked = math.addDays(math.startOfDay(e.start), 8)
        #expect(math.isSameDay(m.selectedEvent!.start, picked))
        #expect(math.minutesSinceMidnight(m.selectedEvent!.start) == math.minutesSinceMidnight(e.start), "the time stays")
        #expect(m.panelMenus.open == nil && m.panelMenus.stop == .date)
    }

    @Test func dateMiniMonthFollowsTypingAndClicks() {
        let m = makeModelV4()
        let e = open(m)
        let math = m.math
        focus(m, .date)
        m.fieldPickerTyped(.date, "14 Nov")
        #expect(m.panelMenus.pickDay.map { math.day($0) == 14 && math.month($0) == 11 } == true)
        #expect(m.panelMenus.pickMonth.map { math.month($0) } == 11)
        m.stepPickMonth(1)
        #expect(m.panelMenus.pickMonth.map { math.month($0) } == 12)
        let day = math.date(year: math.year(e.start), month: 12, day: 3)
        m.pickDate(day)
        #expect(math.isSameDay(m.selectedEvent!.start, day) && m.panelMenus.open == nil)
    }

    // MARK: Time zone

    @Test func zoneListNamesAndSearch() {
        #expect(TimeZoneList.offset(3600) == "GMT+01:00" && TimeZoneList.offset(-16200) == "GMT-04:30" && TimeZoneList.offset(19800) == "GMT+05:30")
        #expect(TimeZoneList.city("America/Argentina/Buenos_Aires") == "Buenos Aires")
        let winter = DemoDataV4.math.date(year: 2026, month: 11, day: 26)
        let all = TimeZoneList.all(at: winter)
        let berlin = all.first { $0.id == "Europe/Berlin" }
        #expect(berlin?.offset == "GMT+01:00" && berlin?.name == "Central European Standard Time" && berlin?.city == "Berlin")
        #expect(all.map(\.seconds) == all.map(\.seconds).sorted(), "by offset")
        #expect(!all.contains { $0.id.hasPrefix("Etc/") || $0.name.hasPrefix("GMT") })
        #expect(TimeZoneList.filter(all, "berlin").first?.id == "Europe/Berlin")
        #expect(TimeZoneList.filter(all, "new york").first?.id == "America/New_York")
        #expect(TimeZoneList.filter(all, "gmt+1").contains { $0.id == "Europe/Berlin" })
        #expect(TimeZoneList.filter(all, "zürich").contains { $0.id == "Europe/Zurich" }, "accents do not matter")
        let summer = DemoDataV4.math.date(year: 2026, month: 7, day: 1)
        #expect(TimeZoneList.entry("Europe/Berlin", at: summer)?.offset == "GMT+02:00")
    }

    @Test func zonePickerByKeyboard() {
        let m = makeModelV4()
        let e = open(m)
        // the field is hidden for now (HORION-25); its menu still works
        #expect(!m.panelStops.contains(.timeZone))
        m.openZonePicker(byKeyboard: true)
        #expect(m.panelMenus.open == .timeZone && m.panelMenus.highlight == "tz:\(e.timeZoneID)")
        for c in "tokyo" { #expect(key(m, String(c), UInt16(0))) }
        #expect(m.panelMenus.zoneQuery == "tokyo" && m.panelMenus.highlight == "tz:Asia/Tokyo")
        #expect(key(m, "", ShortcutResolver.keyDelete) && m.panelMenus.zoneQuery == "toky")
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.selectedEvent?.timeZoneID == "Asia/Tokyo" && m.panelMenus.open == nil && m.panelMenus.stop == .timeZone)
        #expect(m.selectedEvent?.start == e.start, "the moment stays; the zone says where it is kept")
        // the mouse: the button opens the list, typing still searches it
        m.panelMenus.stop = nil
        m.openZonePicker()
        #expect(m.panelMenus.open == .timeZone && m.panelMenus.zoneQuery.isEmpty)
        #expect(key(m, "b", UInt16(11)) && m.panelMenus.zoneQuery == "b")
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape) && m.panelMenus.open == nil)
    }

    @Test func googleSendsTheNewZoneWithTheTimes() {
        let zone = TimeZone(identifier: "Europe/Berlin")!
        let old = CalendarEvent(calendarID: "c", title: "x", start: Date(timeIntervalSince1970: 1_800_000_000), end: Date(timeIntervalSince1970: 1_800_003_600))
        var new = old
        new.timeZoneID = "Asia/Tokyo"
        let g = GoogleMapping.patch(old: old, new: new, zone: zone)
        #expect(g?.start?.timeZone == "Asia/Tokyo" && g?.end?.timeZone == "Asia/Tokyo")
    }

    // MARK: Repeat

    @Test func repeatRules() {
        let math = DemoDataV4.math
        let thu = math.date(year: 2026, month: 11, day: 26, hour: 9)
        #expect(RepeatRules.rule(.weekly, start: thu, math: math) == Recurrence(frequency: .weekly, weekdays: [5]))
        #expect(RepeatRules.choice(of: Recurrence(frequency: .weekly), start: thu, math: math) == .weekly, "no days: the start's day")
        #expect(RepeatRules.choice(of: Recurrence(frequency: .weekly, interval: 3), start: thu, math: math) == nil, "custom")
        #expect(RepeatRules.choice(of: nil, start: thu, math: math) == RepeatChoice.none)
        let fmt = Fmt(math: math)
        #expect(RepeatRules.label(.biweekly, start: thu, fmt: fmt) == "Every 2 weeks on Thu" && RepeatRules.label(.monthly, start: thu, fmt: fmt) == "Monthly on day 26")
        // occurrences
        let weekdays = RepeatRules.starts(RepeatRules.rule(.weekdays, start: thu, math: math)!, first: thu, through: math.addDays(thu, 7), math: math)
        #expect(weekdays.map { math.calendar.component(.weekday, from: $0) } == [5, 6, 2, 3, 4, 5])
        let jan31 = math.date(year: 2027, month: 1, day: 31, hour: 8)
        let monthly = RepeatRules.starts(Recurrence(frequency: .monthly), first: jan31, through: math.addMonths(jan31, 3), math: math)
        #expect(monthly.map(math.month) == [1, 3], "no 31st in February or April")
        // the custom rows
        let every2 = RepeatRules.stepInterval(nil, by: 1, start: thu, math: math)
        #expect(every2 == Recurrence(frequency: .weekly, interval: 2, weekdays: [5]))
        #expect(RepeatRules.stepFrequency(every2, by: 1, start: thu, math: math).frequency == .monthly)
        let ends = RepeatRules.stepUntil(every2, by: 2, start: thu, math: math)
        #expect(ends.until.map { math.month($0) == 1 && math.day($0) == 26 } == true)
        #expect(RepeatRules.stepUntil(RepeatRules.stepUntil(ends, by: -1, start: thu, math: math), by: -1, start: thu, math: math).until == nil)
        let until = RepeatRules.starts(Recurrence(frequency: .daily, until: ends.until), first: thu, through: math.addDays(thu, 400), math: math)
        #expect(until.count == 62, "26 Nov to 26 Jan, both in")
    }

    @Test func repeatMenuByKeyboardMakesASeries() throws {
        let m = makeModelV4()
        let e = open(m)
        #expect(e.recurrence == nil && m.panelStops.contains(.add(.repeats)))
        m.focusPanelStop(.add(.repeats))
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.panelMenus.open == .repeats && m.panelMenus.highlight == "rep:none")
        #expect(key(m, "", ShortcutResolver.keyDown) && key(m, "", ShortcutResolver.keyDown) && key(m, "", ShortcutResolver.keyDown))
        #expect(m.panelMenus.highlight == "rep:weekly")
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        let wd = m.math.calendar.component(.weekday, from: e.start)
        #expect(m.selectedEventID == e.id && m.selectedEvent?.recurrence == Recurrence(frequency: .weekly, weekdays: [wd]))
        let series = m.store.series(of: m.selectedEvent!)
        #expect(series.count > 50 && series.allSatisfy { m.math.calendar.component(.weekday, from: $0.start) == wd })
        #expect(PanelText.editorRepeats(m.selectedEvent!, m.fmt)?.hasPrefix("Every week on") == true)

        // custom: every 2 weeks, ending in two months
        #expect(key(m, " ", 49) && m.panelMenus.open == .repeats && m.panelMenus.highlight == "rep:weekly")
        // one pass through the menu at most: every Down is used, and it ends on the custom row
        for _ in m.repeatChoices where m.panelMenus.highlight != "rep:every" { #expect(key(m, "", ShortcutResolver.keyDown)) }
        try #require(m.panelMenus.highlight == "rep:every")
        #expect(key(m, "", ShortcutResolver.keyRight))
        #expect(m.selectedEvent?.recurrence?.interval == 2 && m.panelMenus.open == .repeats, "the menu stays open on a custom row")
        #expect(key(m, "", ShortcutResolver.keyDown) && key(m, "", ShortcutResolver.keyDown))
        #expect(key(m, "", ShortcutResolver.keyRight) && key(m, "", ShortcutResolver.keyRight))
        #expect(m.selectedEvent?.recurrence?.until != nil)
        #expect(m.store.series(of: m.selectedEvent!).count > 50, "the steps are held while the menu is open")
        // Return writes the steps (Esc would drop them: RepeatFollowUpTests)
        #expect(key(m, "\r", ShortcutResolver.keyReturn) && m.panelMenus.open == nil && m.edits.heldRule == nil)
        let ended = m.store.series(of: m.selectedEvent!)
        #expect((4...5).contains(ended.count), "every 2 weeks for 2 months")

        // and back: does not repeat
        m.openRepeatMenu()
        m.setSelectedRecurrence(nil)
        #expect(m.selectedEvent?.recurrence == nil && m.selectedEvent?.seriesID == nil && m.selectedEventID == e.id)
    }

    /// A weekly series made from a one-off event, open on its second occurrence (one before it, many after).
    func openSeries(_ m: AppModel) throws -> CalendarEvent {
        let e = open(m)
        m.setSelectedRecurrence(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        let first = try #require(m.selectedEvent)
        let wg = try #require(m.store.series(of: first).sorted { $0.start < $1.start }.dropFirst().first)
        m.select(eventID: wg.id)
        try #require(wg.seriesID != nil && m.deleteOffersFollowing(wg), "the demo series has occurrences before and after")
        return wg
    }

    @Test func repeatRuleChangeOfASeries() throws {
        let m = makeModelV4()
        let wg = try openSeries(m)
        m.openRepeatMenu()
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        // v21 `scope: ask`: the new rule waits for All events or This and following
        #expect(m.overlay == .editRecurring(wg.id) && m.edits.recurringEdit?.rule == true && m.panelMenus.open == nil)
        #expect(m.spanChoices(wg.id) == [.cancel, .future, .all] && m.spanChoice == .all)
        #expect(m.store.series(of: wg).allSatisfy { $0.recurrence == wg.recurrence }, "nothing is saved before the choice")
        m.chooseEdit(wg.id, .cancel)
        #expect(m.overlay == nil && m.event(id: wg.id)?.recurrence == wg.recurrence)
    }

    @Test func ruleDialogAllEvents() throws {
        let m = makeModelV4()
        let wg = try openSeries(m)
        let first = try #require(m.store.series(of: wg).map(\.start).min())
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        m.chooseEdit(wg.id, .all)
        let series = m.store.series(of: m.selectedEvent!)
        #expect(m.overlay == nil && m.selectedEvent?.recurrence?.frequency == .daily)
        #expect(series.allSatisfy { $0.recurrence?.frequency == .daily } && series.map(\.start).min() == first, "the whole series, from its first day")
    }

    @Test func ruleDialogThisAndFollowing() throws {
        let m = makeModelV4()
        let wg = try openSeries(m)
        let old = m.store.series(of: wg)
        m.setSelectedRecurrence(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        m.chooseEdit(wg.id, .future)
        let new = try #require(m.selectedEvent)
        #expect(new.recurrence?.frequency == .daily && new.seriesID != wg.seriesID, "a new series starts here")
        let head = m.store.series(of: new)
        #expect(head.allSatisfy { $0.start >= m.math.startOfDay(wg.start) } && head.count > old.filter { $0.start >= wg.start }.count)
        // the old series keeps the days before, with its rule, ending the day before
        let before = old.filter { $0.start < wg.start }.compactMap { m.event(id: $0.id) }
        #expect(!before.isEmpty && before.allSatisfy { $0.recurrence?.frequency == wg.recurrence?.frequency && $0.seriesID == wg.seriesID })
        #expect(before.allSatisfy { $0.recurrence?.until == m.math.addDays(m.math.startOfDay(wg.start), -1) })
    }

    @Test func customStepsOfASeriesWriteOnceWhenTheMenuCloses() throws {
        let m = makeModelV4()
        let wg = try openSeries(m)
        let demo = try #require(m.store as? DemoStore)
        let notices = demo.notices.count
        m.openRepeatMenu(byKeyboard: true)
        for _ in 0..<3 { m.stepCustomRepeat("rep:until", by: 1) }
        m.stepCustomRepeat("rep:until", by: -1)
        #expect(demo.notices.count == notices && m.overlay == nil && m.panelMenus.open == .repeats, "nothing written, nobody told")
        let until = try #require(m.selectedEvent?.recurrence?.until)
        m.closePanelMenu()
        // one question for all the steps, then one write
        #expect(m.overlay == .editRecurring(wg.id) && m.edits.recurringEdit?.rule == true && m.edits.heldRule == nil)
        m.chooseEdit(wg.id, .all)
        #expect(demo.notices.count == notices + 1 && m.selectedEvent?.recurrence?.until == until)
    }

    @Test func aCommonRuleReplacesTheHeldCustomSteps() throws {
        let m = makeModelV4()
        let wg = try openSeries(m)
        m.openRepeatMenu(byKeyboard: true)
        m.stepCustomRepeat("rep:every", by: 1)
        m.pickRepeat(RepeatRules.rule(.daily, start: wg.start, math: m.math))
        // one question, about the daily rule (the base is the stored weekly one)
        #expect(m.overlay == .editRecurring(wg.id) && m.edits.recurringEdit?.edited.recurrence?.frequency == .daily)
        #expect(m.edits.recurringEdit?.base.recurrence == wg.recurrence && m.edits.heldRule == nil)
    }

    @Test func everyPanelMenuOpensLeftOfThePanel() {
        let win = CGSize(width: 1440, height: 900)
        let field = CGRect(x: 1200, y: 300, width: 80, height: 20)
        for m in PanelMenu.allCases {
            let w = PanelMenuLayer.width(m)
            let o = PanelMenuLayer.origin(anchor: field, size: CGSize(width: w, height: 200), in: win)
            #expect(o.width == win.width - PanelMetrics.width - w - 8 && o.height == field.minY - 6, "\(m): over the grid, level with the field")
            // a field low in the window: the menu moves up, 8 pt inside
            let low = PanelMenuLayer.origin(anchor: CGRect(x: 1200, y: 860, width: 80, height: 20), size: CGSize(width: w, height: 300), in: win)
            #expect(low.height == win.height - 300 - 8)
        }
        // a narrow window: the menu stays 8 pt inside on the left
        let narrow = PanelMenuLayer.origin(anchor: field, size: CGSize(width: 296, height: 200), in: CGSize(width: PanelMetrics.width + 100, height: 600))
        #expect(narrow.width == 8)
        #expect(PanelMenuLayer.width(.startTime) == 64 && PanelMenuLayer.width(.endTime) == 144, "the lists hug their rows")
    }

    @Test func storesWriteTheRule() {
        let zone = TimeZone(identifier: "Europe/Berlin")!
        let old = CalendarEvent(calendarID: "c", title: "x", start: Date(timeIntervalSince1970: 1_800_000_000), end: Date(timeIntervalSince1970: 1_800_003_600))
        var new = old
        new.recurrence = Recurrence(frequency: .weekly, interval: 2, weekdays: [2])
        #expect(GoogleMapping.patch(old: old, new: new, zone: zone)?.recurrence == ["RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO"])
        #expect(GoogleMapping.patch(old: new, new: old, zone: zone)?.recurrence == [], "an empty list ends repeating")
        let r = Recurrence(frequency: .monthly, interval: 3, until: Date(timeIntervalSince1970: 1_900_000_000))
        #expect(EventKitStore.convert(EventKitStore.rule(r)) == r)
        let w = Recurrence(frequency: .weekly, weekdays: [2, 4])
        #expect(EventKitStore.convert(EventKitStore.rule(w)) == w)
    }

    // HORION-20: "monthly on the first Monday, 10 times" cannot be held by the menu's fields: the row is read-only, nothing writes it
    @Test func aRuleHorionCannotHoldIsReadOnly() throws {
        let m = makeModelV4()
        let e = open(m)
        let rule = try #require(RRule.parse("RRULE:FREQ=MONTHLY;BYDAY=1MO;COUNT=10"))
        m.setSelectedRecurrence(rule)
        let ev = try #require(m.selectedEvent)
        #expect(ev.recurrence == rule && PanelText.editorRepeats(ev, m.fmt) == "Custom rule" && !m.panelStops.contains(.repeats))
        m.openRepeatMenu(byKeyboard: true)
        #expect(m.panelMenus.open == nil)
        m.stepCustomRepeat("rep:every", by: 1)
        m.writeHeldRule()
        m.pickRepeat(RepeatRules.rule(.daily, start: e.start, math: m.math))
        m.setSelectedRecurrence(nil)
        #expect(m.overlay == nil && m.store.series(of: ev).allSatisfy { $0.recurrence == rule })
        // EventKit: a count or "first Monday" is not held either
        let count = EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, end: EKRecurrenceEnd(occurrenceCount: 10))
        let firstMonday = EKRecurrenceRule(recurrenceWith: .monthly, interval: 1, daysOfTheWeek: [EKRecurrenceDayOfWeek(.monday, weekNumber: 1)],
                                           daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil)
        #expect(!EventKitStore.convert(count).isHeld && !EventKitStore.convert(firstMonday).isHeld)
        // a series whose rule is not read yet (a Google instance) is not changed either
        var unknown = e
        unknown.seriesID = "s"
        #expect(!unknown.ruleEditable)
    }

    // HORION-20: the series' skipped dates stay through two rule changes (the menu's rules have none of their own)
    @Test func aNewRuleKeepsTheSkippedDates() throws {
        let m = makeModelV4()
        let e = open(m)
        var weekly = try #require(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        weekly.dates = ["EXDATE;TZID=Europe/Berlin:20261012T100000"]
        m.setSelectedRecurrence(weekly)
        m.setSelectedRecurrence(RepeatRules.rule(.biweekly, start: e.start, math: m.math))
        m.setSelectedRecurrence(RepeatRules.rule(.weekly, start: e.start, math: m.math))
        #expect(m.overlay == nil && m.selectedEvent?.recurrence?.interval == 1 && m.selectedEvent?.recurrence?.dates == weekly.dates)
    }

    @Test func aNewEventSavesItsRule() {
        let m = makeModelV4()
        let s = m.math.date(on: m.visibleStart, minutes: 7 * 60)
        m.createEvent(start: s, end: s.addingTimeInterval(1800))
        #expect(m.isDraftOpen)
        m.setSelectedTitle("Standup")
        m.setSelectedRecurrence(RepeatRules.rule(.weekdays, start: s, math: m.math))
        #expect(m.selectedEvent?.recurrence?.weekdays == [2, 3, 4, 5, 6])
        m.saveDraft()
        let made = m.store.searchCorpus(around: s).filter { $0.title == "Standup" }
        #expect(made.count > 100 && Set(made.compactMap(\.seriesID)).count == 1)
    }

    // MARK: Participants

    @Test func guestsByKeyboard() throws {
        let m = makeModelV4()
        let e = open(m)
        m.addRow(.participants)
        #expect(m.panelStops.contains(.guest))
        focus(m, .guest)
        m.guestQueryChanged("")
        let list = m.guestSuggestions("")
        try #require(list.count > 2)
        #expect(m.highlightedGuest == nil, "Return adds the first one until the arrows move")
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true))
        #expect(m.highlightedGuest == list[1])
        #expect(key(m, "", ShortcutResolver.keyDown, typing: true) && key(m, "", ShortcutResolver.keyUp, typing: true))
        #expect(m.highlightedGuest == list[1])
        m.addGuest(m.highlightedGuest!)
        #expect(m.selectedEvent!.attendees.contains { $0.email == list[1].email } && m.selectedEvent!.attendees.count == e.attendees.count + 1)
        #expect(m.panelMenus.highlight == nil && m.panelMenus.open == nil)
        // a typed address that nobody has
        m.addGuest("new.person@example.org")
        #expect(m.selectedEvent!.attendees.contains { $0.email == "new.person@example.org" })
    }

    @Test func eventKitCannotAddGuestsAndSaysWhere() throws {
        let m = makeModelV4()
        try #require(m.store is DemoStore)
        (m.store as! DemoStore).canEditParticipants = false
        _ = open(m)
        m.addRow(.participants)
        #expect(!m.panelStops.contains(.guest) && m.panelStops.contains(.guestsCard), "the card in place of the field")
        m.focusPanelStop(.guestsCard)
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.overlay == .settings && m.services.settingsPage == .calendars)
    }
}
