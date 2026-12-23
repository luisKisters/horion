import Testing
import Foundation
@testable import HorionKit

let berlin = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!)
func d(_ y: Int, _ m: Int, _ dd: Int, _ h: Int = 0, _ mi: Int = 0) -> Date { berlin.date(year: y, month: m, day: dd, hour: h, minute: mi) }
let now = d(2026, 9, 29, 2, 32)  // Tuesday

@Suite("Date math")
struct DateMathTests {
    /// HORION-77: after a trip an all-day event of this Mac keeps its id, and the id leads to its day in the new zone.
    @Test func anAllDayEventsIdIsItsDay() throws {
        let home = CalendarMath(timeZone: TimeZone(identifier: "Europe/Berlin")!), away = CalendarMath(timeZone: TimeZone(identifier: "America/New_York")!)
        let day = home.date(year: 2026, month: 10, day: 5), there = away.date(year: 2026, month: 10, day: 5)
        let id = EventKitMapping.id("a@b:1", start: day, isAllDay: true, math: home)
        #expect(id == EventKitMapping.id("a@b:1", start: there, isAllDay: true, math: away))
        let p = try #require(EventKitMapping.parts(id, math: away))
        #expect(p.base == "a@b:1" && p.start == there)
        let timed = EventKitMapping.id("a@b:1", start: day, isAllDay: false, math: home)
        #expect(EventKitMapping.parts(timed, math: away)?.start == day && EventKitMapping.parts("none", math: home) == nil)
    }

    @Test func weekStartsOnMonday() {
        #expect(berlin.startOfWeek(d(2026, 9, 29, 15)) == d(2026, 9, 28))
        #expect(berlin.startOfWeek(d(2026, 10, 4, 23, 59)) == d(2026, 9, 28))   // Sunday belongs to the week before
        #expect(berlin.startOfWeek(d(2026, 9, 28)) == d(2026, 9, 28))
    }
    @Test func sundayWeekStartOption() {
        let us = CalendarMath(timeZone: berlin.timeZone, firstWeekday: 1)
        #expect(us.startOfWeek(d(2026, 9, 29)) == d(2026, 9, 27))
    }
    @Test func miniMonthGridMatchesReference() {
        let g = berlin.monthGrid(for: d(2026, 9, 29))
        #expect(g.count == 6)
        #expect(g[0].map { berlin.day($0) } == [31, 1, 2, 3, 4, 5, 6])
        #expect(g[5].map { berlin.day($0) } == [5, 6, 7, 8, 9, 10, 11])
    }
    @Test func daysBetweenAcrossDST() {
        // Europe/Berlin leaves DST on Oct 25 2026: that day has 25 hours.
        #expect(berlin.daysBetween(d(2026, 10, 24, 23), d(2026, 10, 26, 1)) == 2)
        #expect(berlin.addDays(d(2026, 10, 24, 10), 1) == d(2026, 10, 25, 10))
    }
    @Test func leftAlignedWeekStartsToday() {
        #expect(berlin.visibleStart(mode: .week, anchor: d(2026, 9, 29, 12), leftAligned: true) == d(2026, 9, 29))
        #expect(berlin.visibleStart(mode: .week, anchor: d(2026, 9, 29, 12), leftAligned: false) == d(2026, 9, 28))
    }
}

@Suite("All-day lanes")
struct AllDayTests {
    @Test func packsWithoutGaps() {
        // Mirrors Fri-Sun of the reference week: two 3-day banners, then one-day items fill lanes below.
        let l = AllDayPacker.pack([
            AllDayItem(id: "birthday", firstDay: 5, lastDay: 5),
            AllDayItem(id: "unity", firstDay: 5, lastDay: 5),
            AllDayItem(id: "at", firstDay: 4, lastDay: 6),
            AllDayItem(id: "away", firstDay: 4, lastDay: 6),
            AllDayItem(id: "know", firstDay: 4, lastDay: 4),
        ], dayCount: 7)
        func lane(_ id: String) -> Int { l.placements.first { $0.id == id }!.lane }
        #expect(lane("at") == 0 && lane("away") == 1 && lane("know") == 2)
        #expect(lane("birthday") == 2 && lane("unity") == 3)
        #expect(l.laneCount == 4)
    }
    @Test func clipsToVisibleRange() {
        let l = AllDayPacker.pack([AllDayItem(id: "x", firstDay: -3, lastDay: 10), AllDayItem(id: "out", firstDay: 8, lastDay: 9)], dayCount: 7)
        #expect(l.placements.count == 1)
        let x = l.placements[0]
        #expect(x.firstDay == 0 && x.lastDay == 6 && x.clippedLeft && x.clippedRight)
    }
    @Test func collapsedCountsHiddenPerDay() {
        let l = AllDayPacker.pack((0..<4).map { AllDayItem(id: "e\($0)", firstDay: 1, lastDay: 2) }, dayCount: 7)
        let c = l.collapsed(maxLanes: 2)
        #expect(c.visible.count == 2)
        #expect(c.hiddenPerDay == [0, 2, 2, 0, 0, 0, 0])
    }
}

@Suite("Range layout")
struct RangeLayoutTests {
    @Test func splitsMidnightCrossingEventAcrossDays() {
        let ev = CalendarEvent(calendarID: "c", title: "Night", start: d(2026, 9, 29, 22), end: d(2026, 9, 30, 2))
        let days = berlin.days(from: d(2026, 9, 28), count: 7)
        let l = RangeLayoutBuilder.build(events: [ev], days: days, math: berlin)
        #expect(l.timed[1].count == 1 && l.timed[1][0].startMinute == 1320 && l.timed[1][0].endMinute == 1440)
        #expect(l.timed[2].count == 1 && l.timed[2][0].startMinute == 0 && l.timed[2][0].endMinute == 120)
    }
    @Test func eventEndingAtMidnightDoesNotSpill() {
        let ev = CalendarEvent(calendarID: "c", title: "Late", start: d(2026, 9, 29, 23), end: d(2026, 9, 30, 0))
        let l = RangeLayoutBuilder.build(events: [ev], days: berlin.days(from: d(2026, 9, 28), count: 7), math: berlin)
        #expect(l.timed[2].isEmpty)
        #expect(l.timed[1][0].endMinute == 1440)
    }
    @Test func timedEventOfADayOrMoreGoesToAllDayLane() {
        let ev = CalendarEvent(calendarID: "c", title: "Visit", start: d(2026, 9, 29, 8), end: d(2026, 10, 1, 9))
        let l = RangeLayoutBuilder.build(events: [ev], days: berlin.days(from: d(2026, 9, 28), count: 7), math: berlin)
        #expect(l.timedCount == 0)
        #expect(l.allDay.placements.count == 1 && l.allDay.placements[0].firstDay == 1 && l.allDay.placements[0].lastDay == 3)
    }
    @Test func multiDayEventEndingAtMidnightEndsTheDayBefore() {
        let ev = CalendarEvent(calendarID: "c", title: "Stay", start: d(2026, 9, 29, 10), end: d(2026, 10, 1, 0))
        let l = RangeLayoutBuilder.build(events: [ev], days: berlin.days(from: d(2026, 9, 28), count: 7), math: berlin)
        #expect(l.allDay.placements[0].firstDay == 1 && l.allDay.placements[0].lastDay == 2)
    }
    @Test func allDayEndIsExclusive() {
        let ev = CalendarEvent(calendarID: "c", title: "Trip", start: d(2026, 10, 2), end: d(2026, 10, 5), isAllDay: true)
        let l = RangeLayoutBuilder.build(events: [ev], days: berlin.days(from: d(2026, 9, 28), count: 7), math: berlin)
        #expect(l.allDay.placements[0].firstDay == 4 && l.allDay.placements[0].lastDay == 6)
    }
}

@Suite("Go to date")
struct GoToDateTests {
    func parse(_ s: String) -> Date? { GoToDateParser.parse(s, now: now, math: berlin) }
    @Test func keywords() {
        #expect(parse("today") == d(2026, 9, 29))
        #expect(parse("Tomorrow") == d(2026, 9, 30))
        #expect(parse("yesterday") == d(2026, 9, 28))
    }
    @Test func monthNames() {
        #expect(parse("oct 12") == d(2026, 10, 12))
        #expect(parse("October 12th") == d(2026, 10, 12))
        #expect(parse("12 oct") == d(2026, 10, 12))
        #expect(parse("dec 24 2027") == d(2027, 12, 24))
    }
    @Test func germanAndIso() {
        #expect(parse("12.10.") == d(2026, 10, 12))
        #expect(parse("12.10.2026") == d(2026, 10, 12))
        #expect(parse("2026-12-24") == d(2026, 12, 24))
        #expect(parse("24.12.27") == d(2027, 12, 24))
    }
    @Test func weekdays() {
        #expect(parse("friday") == d(2026, 10, 2))
        #expect(parse("next friday") == d(2026, 10, 9))     // Tue -> Friday of next calendar week
        #expect(parse("tuesday") == d(2026, 10, 6))      // the same weekday means next week
        #expect(parse("last monday") == d(2026, 9, 28))
    }
    @Test func relative() {
        #expect(parse("in 3 days") == d(2026, 10, 2))
        #expect(parse("in 2 weeks") == d(2026, 10, 13))
        #expect(parse("next week") == d(2026, 10, 5))
    }
    @Test func rejectsGarbageAndImpossibleDates() {
        #expect(parse("") == nil)
        #expect(parse("banana") == nil)
        #expect(parse("31.02.") == nil)
        #expect(parse("2026-13-01") == nil)
    }
}

@Suite("Commands")
struct CommandTests {
    @Test func emptyQueryKeepsTheMockupOrder() {
        let ids = CommandRegistry.matching("", hasSelection: false).map(\.id)
        #expect(ids.first == .newEvent && ids.last == .shortcuts)
        #expect(!ids.contains(.deleteSelected))
        #expect(CommandRegistry.matching("", hasSelection: true).map(\.id).contains(.deleteSelected))
    }
    @Test func contiguousMatchOutranksSubsequence() {
        #expect(CommandRegistry.matching("mont", hasSelection: false).first?.id == .viewMonth)
        #expect(CommandRegistry.matching("gtd", hasSelection: false).first?.id == .goToDate)
    }
    @Test func noMatchIsEmpty() { #expect(CommandRegistry.matching("zzzq", hasSelection: false).isEmpty) }
}

@Suite("Upcoming")
struct UpcomingTests {
    let fmt = Fmt(math: berlin)
    func ev(_ t: String, _ start: Date, mins: Int = 30, allDay: Bool = false, status: ResponseStatus = .confirmed) -> CalendarEvent {
        CalendarEvent(calendarID: "c", title: t, start: start, end: start.addingTimeInterval(Double(mins) * 60), isAllDay: allDay, status: status)
    }
    @Test func nextEventIsLifted() {
        let s = Upcoming.summarize(events: [
            ev("Pack gym bag", d(2026, 9, 29, 7, 30)), ev("Meal Prep", d(2026, 9, 29, 7, 30)),
            ev("Data Structures", d(2026, 9, 29, 8)), ev("Public Policy", d(2026, 9, 30, 10, 10)),
        ], now: now, fmt: fmt)
        #expect(s.next?.title == "Meal Prep")
        #expect(s.sections.map(\.title) == ["Today", "Tomorrow"])
        #expect(s.sections[0].events.map(\.title) == ["Pack gym bag", "Data Structures"])
    }
    @Test func skipsAllDayDeclinedAndPast() {
        let s = Upcoming.summarize(events: [
            ev("Holiday", d(2026, 9, 29), allDay: true), ev("Declined", d(2026, 9, 29, 9), status: .declined),
            ev("Past", d(2026, 9, 28, 9)), ev("Real", d(2026, 9, 29, 9)),
        ], now: now, fmt: fmt)
        #expect(s.next?.title == "Real")
        #expect(s.sections.isEmpty)
    }
    @Test func laterDaysUseWeekdayDate() {
        let s = Upcoming.summarize(events: [ev("A", d(2026, 10, 1, 8)), ev("B", d(2026, 10, 1, 9))], now: now, fmt: fmt)
        #expect(s.sections.map(\.title) == ["Thu Oct 1"])
    }
    @Test func noEvents() {
        let s = Upcoming.summarize(events: [], now: now, fmt: fmt)
        #expect(s.next == nil && s.sections.isEmpty)
    }
    @Test func ongoingEventIsNext() {
        let s = Upcoming.summarize(events: [ev("Now", d(2026, 9, 29, 2, 0), mins: 60)], now: now, fmt: fmt)
        #expect(s.next?.title == "Now" && s.sections.isEmpty)
    }
}

@Suite("Text formatting")
struct FormatTests {
    let fmt = Fmt(math: berlin)
    @Test func recurrenceText() {
        let start = d(2026, 9, 30, 10, 10)
        let t = RecurrenceDescriber.describe(Recurrence(frequency: .weekly, until: d(2026, 12, 18)), start: start, fmt: fmt)
        #expect(t.lead == "Every week")
        #expect(t.rest == "on Wed until Dec 18")
        #expect(RecurrenceDescriber.describe(Recurrence(frequency: .daily), start: start, fmt: fmt).full == "Every day")
        #expect(RecurrenceDescriber.describe(Recurrence(frequency: .weekly, interval: 2, weekdays: [4, 2]), start: start, fmt: fmt).full == "Every 2 weeks on Mon, Wed")
        #expect(RecurrenceDescriber.describe(Recurrence(frequency: .weekly, weekdays: [2, 3, 4, 5, 6]), start: start, fmt: fmt).lead == "Every weekday")
    }
    @Test func timeAndDates() {
        #expect(fmt.time(d(2026, 9, 29, 7, 5)) == "07:05")
        #expect(Fmt(math: berlin, use24h: false).time(d(2026, 9, 29, 15, 5)) == "3:05 PM")
        #expect(fmt.monthTitle(d(2026, 9, 29)) == "September 2026")
        #expect(fmt.inspectorDate(d(2026, 9, 30)) == "Wed Sep 30")
    }
}

@Suite("Search and undo")
struct SearchUndoTests {
    @Test func searchIsDiacriticInsensitiveAndAllWordsMustMatch() {
        let evs = [
            CalendarEvent(calendarID: "c", title: "SEND HALF-YEAR NOTES", start: d(2026, 9, 30, 7, 30), end: d(2026, 9, 30, 8)),
            CalendarEvent(calendarID: "c", title: "Calculus", start: d(2026, 9, 29, 12), end: d(2026, 9, 29, 13), location: "Room 2"),
            CalendarEvent(calendarID: "c", title: "Calculus", start: d(2026, 9, 29, 15), end: d(2026, 9, 29, 16)),
        ]
        #expect(EventSearch.search(evs, query: "half year", math: berlin).flatMap(\.events).count == 1)
        #expect(EventSearch.search(evs, query: "calculus room", math: berlin).flatMap(\.events).count == 1)
        #expect(EventSearch.search(evs, query: "calculus", math: berlin).count == 1)     // grouped in one day
        #expect(EventSearch.search(evs, query: "  ", math: berlin).isEmpty)
    }
    @Test func searchLimitKeepsEventsNearestReference() {
        let evs = (0..<50).map { CalendarEvent(calendarID: "c", title: "Daily", start: d(2026, 9, 1).addingTimeInterval(Double($0) * 86400), end: d(2026, 9, 1).addingTimeInterval(Double($0) * 86400 + 60)) }
        let g = EventSearch.search(evs, query: "daily", math: berlin, near: d(2026, 10, 15), limit: 5).flatMap(\.events)
        #expect(g.count == 5 && g.allSatisfy { $0.start >= d(2026, 10, 8) })
    }
    @Test func undoStackCapsAndPopsNewestFirst() {
        var u = UndoStack(limit: 2)
        let e = CalendarEvent(calendarID: "c", title: "x", start: now, end: now)
        u.push(.created(e)); u.push(.deleted(e)); u.push(.updated(old: e, new: e))
        #expect(u.changes.count == 2)
        if case .updated = u.pop()! {} else { Issue.record("expected updated first") }
    }
}

@Suite("EventKit mapping")
struct EventKitMappingTests {
    @Test func hexFromComponents() {
        #expect(EventKitMapping.hex(red: 1, green: 0.5, blue: 0) == "#FF8000")
        #expect(EventKitMapping.hex(red: 2, green: -1, blue: 0.2) == "#FF0033")
    }
    @Test func groupsCalendarsUnderGoogleAccountAndPutsDefaultFirst() {
        let sources = [RawSource(id: "s2", title: "Holidays", type: .subscribed),
                       RawSource(id: "s1", title: "alex@mail.example.com", type: .calDAV),
                       RawSource(id: "s0", title: "Empty", type: .calDAV)]
        let cals = [RawCalendar(id: "c2", sourceID: "s1", title: "Zeta", type: .calDAV, red: 0, green: 0, blue: 1, allowsContentModifications: true),
                    RawCalendar(id: "c1", sourceID: "s1", title: "Personal", type: .calDAV, red: 1, green: 0, blue: 0, allowsContentModifications: true),
                    RawCalendar(id: "c3", sourceID: "s2", title: "Feiertage", type: .subscription, red: 0, green: 1, blue: 0, allowsContentModifications: false)]
        let a = EventKitMapping.accounts(sources: sources, calendars: cals, defaultCalendarID: "c2")
        #expect(a.map(\.name) == ["alex@mail.example.com", "Subscribed calendars"])   // empty source dropped, subscribed last
        #expect(a[0].calendars.map(\.title) == ["Zeta", "Personal"])
        #expect(a[0].calendars[0].isDefault)
        #expect(a[1].calendars[0].icon == .feed && !a[1].calendars[0].isWritable)
    }
    @Test func readOnlyCalendarsAreNotWritable() {
        let c = RawCalendar(id: "c", sourceID: "s", title: "Shared", type: .calDAV, red: 0, green: 0, blue: 0, allowsContentModifications: false)
        let a = EventKitMapping.accounts(sources: [RawSource(id: "s", title: "iCloud", type: .mobileMe)], calendars: [c], defaultCalendarID: nil)
        #expect(a[0].calendars[0].isWritable == false)
    }
    @Test func localSourceGetsFriendlyName() {
        #expect(EventKitMapping.accountName(RawSource(id: "l", title: "Default", type: .local)) == "On My Mac")
    }
}

@Suite("Shortcuts")
struct ShortcutTests {
    func r(_ c: String, code: UInt16 = 0, cmd: Bool = false, opt: Bool = false, ctrl: Bool = false, shift: Bool = false, text: Bool = false) -> ShortcutAction? {
        ShortcutResolver.resolve(KeyInput(characters: c, keyCode: code, command: cmd, option: opt, control: ctrl, shift: shift), textFocused: text)
    }
    @Test func singleKeys() {
        #expect(r("t") == .today); #expect(r("j") == .nextPeriod); #expect(r("k") == .previousPeriod)
        #expect(r("c") == .createEvent); #expect(r("w") == .viewWeek); #expect(r(".") == .goToDate)
        #expect(r("?", shift: true) == .showShortcuts); #expect(r("`") == .toggleRightColumn); #expect(r("f") == .meetWith); #expect(r("/") == .searchEvents); #expect(r("p") == nil)
    }
    @Test func bareKeysAreSwallowedByTextFields() {
        #expect(r("t", text: true) == nil)
        #expect(r("c", text: true) == nil)
        #expect(r("", code: 51, text: true) == nil)   // backspace edits text, does not delete the event
    }
    @Test func commandKeysWorkWhileTyping() {
        #expect(r("k", cmd: true, text: true) == .commandMenu)
        #expect(r(",", cmd: true, text: true) == .settings)
    }
    @Test func modifiedVariants() {
        #expect(r("t", opt: true) == nil)
        #expect(r("k", cmd: true, ctrl: true) == nil); #expect(r("b", cmd: true) == .toggleRightColumn)
        #expect(r(",", cmd: true) == .settings)
        #expect(r("1", cmd: true) == .mainWindow)
        #expect(r("z", cmd: true) == .undo)
        #expect(r("z", cmd: true, text: true) == nil)  // text field owns its own undo
        #expect(r("r", cmd: true) == .refresh)
    }
}

/// The same keys on other keyboards. A line is a key: its code, what it types, with ⇧, with ⌘ (as Apple's layouts have it).
@Suite("Shortcuts on other keyboards")
struct KeyboardLayoutTests {
    enum Layout: String, CaseIterable { case us, german, french, russian }
    struct Key { var code: UInt16, plain: String, shift: String, command: String }
    static let keys: [Layout: [Key]] = [
        .us: [Key(code: 17, plain: "t", shift: "T", command: "t"), Key(code: 40, plain: "k", shift: "K", command: "k"), Key(code: 6, plain: "z", shift: "Z", command: "z"),
              Key(code: 13, plain: "w", shift: "W", command: "w"), Key(code: 46, plain: "m", shift: "M", command: "m"), Key(code: 3, plain: "f", shift: "F", command: "f"),
              Key(code: 20, plain: "3", shift: "#", command: "3"), Key(code: 18, plain: "1", shift: "!", command: "1"), Key(code: 43, plain: ",", shift: "<", command: ","),
              Key(code: 44, plain: "/", shift: "?", command: "/"), Key(code: 47, plain: ".", shift: ">", command: "."), Key(code: 33, plain: "[", shift: "{", command: "["),
              Key(code: 24, plain: "=", shift: "+", command: "="), Key(code: 27, plain: "-", shift: "_", command: "-")],
        .german: [Key(code: 17, plain: "t", shift: "T", command: "t"), Key(code: 40, plain: "k", shift: "K", command: "k"), Key(code: 16, plain: "z", shift: "Z", command: "z"),
                  Key(code: 13, plain: "w", shift: "W", command: "w"), Key(code: 46, plain: "m", shift: "M", command: "m"), Key(code: 3, plain: "f", shift: "F", command: "f"),
                  Key(code: 20, plain: "3", shift: "\u{A7}", command: "3"), Key(code: 18, plain: "1", shift: "!", command: "1"), Key(code: 43, plain: ",", shift: ";", command: ","),
                  Key(code: 26, plain: "7", shift: "/", command: "7"), Key(code: 27, plain: "\u{DF}", shift: "?", command: "\u{DF}"), Key(code: 47, plain: ".", shift: ":", command: "."),
                  Key(code: 33, plain: "\u{FC}", shift: "\u{DC}", command: "\u{FC}"), Key(code: 30, plain: "+", shift: "*", command: "+"), Key(code: 44, plain: "-", shift: "_", command: "-"),
                  Key(code: 6, plain: "y", shift: "Y", command: "y")],
        .french: [Key(code: 17, plain: "t", shift: "T", command: "t"), Key(code: 40, plain: "k", shift: "K", command: "k"), Key(code: 13, plain: "z", shift: "Z", command: "z"),
                  Key(code: 6, plain: "w", shift: "W", command: "w"), Key(code: 41, plain: "m", shift: "M", command: "m"), Key(code: 3, plain: "f", shift: "F", command: "f"),
                  Key(code: 20, plain: "\"", shift: "3", command: "\""), Key(code: 18, plain: "&", shift: "1", command: "&"), Key(code: 46, plain: ",", shift: "?", command: ","),
                  Key(code: 47, plain: ":", shift: "/", command: ":"), Key(code: 43, plain: ";", shift: ".", command: ";"), Key(code: 19, plain: "\u{E9}", shift: "2", command: "\u{E9}")],
        .russian: [Key(code: 17, plain: "\u{435}", shift: "\u{415}", command: "t"), Key(code: 40, plain: "\u{43B}", shift: "\u{41B}", command: "k"), Key(code: 6, plain: "\u{44F}", shift: "\u{42F}", command: "z"),
                   Key(code: 13, plain: "\u{446}", shift: "\u{426}", command: "w"), Key(code: 46, plain: "\u{44C}", shift: "\u{42C}", command: "m"), Key(code: 3, plain: "\u{430}", shift: "\u{410}", command: "f"),
                   Key(code: 20, plain: "3", shift: "\u{2116}", command: "3"), Key(code: 18, plain: "1", shift: "!", command: "1"), Key(code: 43, plain: "\u{431}", shift: "\u{411}", command: ","),
                   Key(code: 44, plain: "/", shift: "?", command: "/"), Key(code: 47, plain: "\u{44E}", shift: "\u{42E}", command: ".")],
    ]
    func press(_ l: Layout, _ code: UInt16, cmd: Bool = false, shift: Bool = false) -> ShortcutAction? {
        let k = Self.keys[l]!.first { $0.code == code }!
        return ShortcutResolver.resolve(KeyInput(characters: shift ? k.shift : k.plain, keyCode: code, command: cmd, shift: shift, withCommand: k.command), textFocused: false)
    }

    @Test(arguments: Layout.allCases) func lettersAndCommandKeysWorkEverywhere(_ l: Layout) {
        #expect(press(l, 17) == .today && press(l, 40) == .previousPeriod && press(l, 3) == .meetWith)
        #expect(press(l, l == .french ? 6 : 13) == .viewWeek && press(l, l == .french ? 41 : 46) == .viewMonth)
        #expect(press(l, 40, cmd: true) == .commandMenu && press(l, 3, cmd: true) == .searchEvents)
        let z: UInt16 = switch l { case .german: 16; case .french: 13; default: 6 }
        #expect(press(l, z, cmd: true) == .undo && press(l, z, cmd: true, shift: true) == nil)
        #expect(press(l, l == .french ? 46 : 43, cmd: true) == .settings)
        #expect(press(l, 18, cmd: true, shift: l == .french) == .mainWindow)
    }

    @Test func signsAndDigitsAreWhereTheKeyboardHasThem() {
        #expect(press(.us, 44) == .searchEvents && press(.us, 44, shift: true) == .showShortcuts)
        #expect(press(.german, 26, shift: true) == .searchEvents, "/ is ⇧7")
        #expect(press(.german, 27, shift: true) == .showShortcuts && press(.german, 26) == .viewDays(7))
        #expect(press(.french, 47, shift: true) == .searchEvents && press(.french, 46, shift: true) == .showShortcuts)
        #expect(press(.russian, 44) == .searchEvents && press(.russian, 44, shift: true) == .showShortcuts)
        #expect(press(.us, 47) == .goToDate && press(.german, 47) == .goToDate && press(.french, 43, shift: true) == .goToDate && press(.russian, 47) == .goToDate)
        #expect(press(.us, 20) == .viewDays(3) && press(.german, 20) == .viewDays(3) && press(.russian, 20) == .viewDays(3))
        #expect(press(.french, 20, shift: true) == .viewDays(3) && press(.french, 19, shift: true) == .viewDays(2))
        #expect(press(.us, 20, shift: true) == nil && press(.german, 20, shift: true) == nil)
    }

    /// Horion gives [ ] + - and a bare comma no meaning. The keys at their US places on other keyboards must not get one either.
    @Test func otherSignsDoNothing() {
        for (l, codes) in [(Layout.us, [33, 24, 27, 43]), (.german, [33, 30, 44, 43]), (.french, [46])] as [(Layout, [UInt16])] {
            for c in codes { #expect(press(l, c) == nil, "\(l) \(c)") }
        }
    }
}

@Suite("Free slot")
struct FreeSlotTests {
    @Test func skipsBusyBlocks() {
        #expect(FreeSlot.next(from: 600, duration: 60, busy: [(600, 700)]) == 720)
        #expect(FreeSlot.next(from: 610, duration: 30, busy: []) == 630)
        #expect(FreeSlot.next(from: 1400, duration: 60, busy: []) == nil)
        #expect(FreeSlot.next(from: 0, duration: 30, busy: [(0, 1440)]) == nil)
    }
}

@Suite("Time parser")
struct TimeParserTests {
    @Test func formats() {
        #expect(TimeParser.parse("9") == 540); #expect(TimeParser.parse("930") == 570); #expect(TimeParser.parse("09:30") == 570)
        #expect(TimeParser.parse("9.30") == 570); #expect(TimeParser.parse("9:30 pm") == 21 * 60 + 30); #expect(TimeParser.parse("12am") == 0)
        #expect(TimeParser.parse("25:00") == nil); #expect(TimeParser.parse("abc") == nil); #expect(TimeParser.parse("13pm") == nil)
    }
}
