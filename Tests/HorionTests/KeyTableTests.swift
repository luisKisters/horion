import Testing
import Foundation
import CoreGraphics
import HorionKit
@testable import Horion

/// The key table with the real model behind it: every path ends in a state that makes sense.
@MainActor
@Suite("Keys and the column's modes")
struct KeyTableTests {
    func event(_ m: AppModel, _ title: String) -> CalendarEvent { m.layout.timed.flatMap { $0 }.first { $0.event.title == title }!.event }
    func draft(_ m: AppModel, title: String = "", day: Int = 3) -> CalendarEvent {
        let s = m.math.date(on: m.visibleDays[day], minutes: 15 * 60)
        let e = m.createEvent(start: s, end: s.addingTimeInterval(3600))!
        if !title.isEmpty { m.updateSelected { $0.title = title } }
        return e
    }
    func click(_ m: AppModel, day: Int, minute: Int) {
        let g = m.gridGeometry, p = CGPoint(x: (Double(day) + 0.5) * g.dayWidth, y: g.yPos(minute))
        m.gridMouseDown(p); m.gridMouseUp(p)
    }

    /// The model in each state a key can meet, with the text field the state speaks of.
    func model(in s: KeyState) -> (AppModel, typing: Bool)? {
        let m = makeModelV4()
        func open() { let e = event(m, "Club committee"); m.select(eventID: e.id) }
        func caret(_ c: KeyState.Caret) -> Bool { m.panelMenus.stop = c == .none ? .allDay : c == .line ? .title : .notes; return c != .none }
        switch s {
        case .rest: return (m, false)
        case .cursor(onEvent: false): m.placeCursor(day: m.visibleDays[3], minute: 3 * 60); return (m, false)
        case .cursor(onEvent: true): m.placeCursor(day: event(m, "Club committee").start, minute: m.math.minutesSinceMidnight(event(m, "Club committee").start)); return (m, false)
        case .event: open(); return (m, false)
        case .field(let c): open(); return (m, caret(c))
        case .draft(let c): _ = draft(m, title: "Lunch"); let t = caret(c); if !t { m.panelMenus.stop = nil }; return (m, t)
        case .offer: _ = draft(m, title: "Lunch 13:00"); m.panelMenus.stop = .title; return (m, true)
        case .search: m.focusColumnSearch(); m.setColumnQuery("walk"); return (m, true)
        case .menu: open(); m.openPanelMenu(.reminders); return (m, false)
        case .calendars: m.openCalendars(); return (m, false)
        case .commandMenu(let mode): m.openPalette(mode ? .goTo : .all); return (m, true)
        case .sheet: m.overlay = .settings; return (m, false)
        case .dialog: open(); m.overlay = .deleteRecurring(m.selectedEventID!); return (m, false)
        case .dragging:
            let g = m.gridGeometry
            m.gridMouseDown(CGPoint(x: 3.5 * g.dayWidth, y: g.yPos(180))); m.gridMouseDragged(CGPoint(x: 3.5 * g.dayWidth, y: g.yPos(300)))
            return (m, false)
        }
    }

    /// The model lands where the table says, for every key in every state.
    @Test(arguments: KeyState.all) func theModelFollowsTheTable(_ s: KeyState) {
        for k in StateKey.allCases where k != .clickEmpty && k != .clickEvent {
            guard let (m, typing) = model(in: s) else { continue }
            #expect(m.keyState(typing: typing) == s, "\(s) is not set up")
            let under = [.menu, .dialog].contains(s) ? KeyState.event : .rest
            let want = KeyStates.next(s, k)
            let used = m.press(k, typing: typing)
            #expect(used == (want.effect != .toControl), "\(s) × \(k)")
            // a one-line field writes its text, then hands back
            if !used, want.state != s { m.returnInField() }
            var still = false
            switch want.state ?? under { case .field(let c), .draft(let c): still = c != .none; case .offer, .search, .commandMenu: still = true; default: break }
            if want.effect == .editTitle || want.effect == .newAtCursor { m.panelMenus.stop = .title }      // the view does this when the field has the keyboard
            let got = m.keyState(typing: still)
            if case .cursor = got, case .cursor? = want.state { continue }      // on an event or not: `cursorEvent`
            #expect(got == want.state ?? under, "\(s) × \(k)")
        }
    }

    @Test func clicksInTheGridFollowTheTableToo() {
        for s in KeyState.all {
            if [.menu, .calendars, .commandMenu(mode: false), .commandMenu(mode: true), .sheet, .dialog, .dragging].contains(s) { continue }
            let (m, _) = model(in: s)!
            click(m, day: 5, minute: 3 * 60)
            #expect(m.keyState() == KeyStates.next(s, .clickEmpty).state && m.gridCursor == GridCursor(day: m.visibleDays[5], start: 180) && m.draft == nil, "\(s)")
            let (n, _) = model(in: s)!
            let e = n.layout.timed[1].first { $0.event.title == "Standup" }!, r = n.gridGeometry.rect(for: e)
            n.gridMouseDown(CGPoint(x: r.midX, y: r.midY)); n.gridMouseUp(CGPoint(x: r.midX, y: r.midY))
            #expect(n.selectedEventID == e.event.id && n.keyState() == KeyStates.next(s, .clickEvent).state && n.chromeState.columnQuery.isEmpty, "\(s)")
        }
    }

    // MARK: A day and time in the title

    @Test func anOfferIsTakenOnlyWithReturn() {
        let m = makeModelV4()
        let e = draft(m)
        m.panelMenus.stop = .title
        let tomorrow = m.math.addDays(m.math.startOfDay(m.now), 1)
        func type(_ s: String) { m.updateSelected { $0.title = s } }
        type("Review 2026 plan")
        #expect(m.titleOffer == nil)
        type("Lunch with Maya tomorrow 13:00 2h")
        #expect(m.titleOffer != nil && m.draft?.start == e.start, "an offer changes nothing")
        m.press(.escape, typing: true)
        #expect(m.titleOffer == nil && m.draft?.title == "Lunch with Maya tomorrow 13:00 2h" && m.draft?.start == e.start)
        type("Lunch with Maya and Theo tomorrow 13:00 2h")
        #expect(m.titleOffer == nil, "Esc said no to this time")
        type("Lunch with Maya tomorrow 14:00")
        m.press(.enter, typing: true)
        #expect(m.draft?.title == "Lunch with Maya" && m.draft?.start == m.math.date(on: tomorrow, minutes: 14 * 60) && m.draft?.durationMinutes == 60)
        #expect(m.titleOffer == nil && m.visibleDays.contains { m.math.isSameDay($0, tomorrow) })
        #expect(m.keyState(typing: true) == .draft(.line), "the next Return saves")
    }

    @Test func savingAnotherWayKeepsTheWords() {
        let m = makeModelV4()
        let e = draft(m, title: "Lunch tomorrow 13:00")
        m.panelMenus.stop = .title
        m.press(.commandEnter, typing: true)
        #expect(m.event(id: e.id)?.title == "Lunch tomorrow 13:00" && m.event(id: e.id)?.start == e.start)
    }

    @Test func anAllDayOfferTakesTheAllDayDefaults() {
        let m = makeModelV4()
        _ = draft(m, title: "Conference tomorrow all day")
        m.panelMenus.stop = .title
        m.takeTitleOffer()
        let d = m.draft!
        #expect(d.isAllDay && d.title == "Conference" && d.availability == EditorRows.defaultAvailability(allDay: true) && d.reminders == m.defaultReminders(d))
    }

    // MARK: Search

    @Test func searchMovesTheGridAndEscPutsItBack() {
        let m = makeModelV4()
        m.select(eventID: event(m, "Club committee").id)
        m.step(2 - 1); m.step(1)
        let start = m.visibleStart
        m.gridScrollY = 123
        m.focusColumnSearch()
        #expect(m.column == .search && m.selectedEventID == nil)
        m.setColumnQuery("walk")
        #expect(m.visibleStart == start && m.searchPreviewID == nil, "typing does not move the grid")
        #expect(m.press(.up, typing: true))
        #expect(m.searchPreviewID == m.highlightedResult?.id && m.visibleStart != start)
        #expect(m.press(.escape, typing: true))
        #expect(m.column == .agenda && m.visibleStart == start && m.gridState.scrollTarget == 123 && m.chromeState.columnQuery.isEmpty && !m.chromeState.searchFocused)
    }

    @Test func theFirstHighlightIsTheNextResultAndReturnOpensIt() {
        let m = makeModelV4()
        m.setColumnQuery("walk")
        let hits = m.columnResults.flatMap(\.events)
        #expect(m.highlightedResult == hits.first { $0.end > m.now })
        let next = m.highlightedResult!
        m.press(.enter, typing: true)
        #expect(m.selectedEventID == next.id && m.chromeState.columnQuery.isEmpty && m.searchText.isEmpty)
        m.press(.escape)
        #expect(m.column == .agenda && m.keyState() == .rest, "the search does not come back")
        m.setColumnQuery("quokka")
        m.press(.enter, typing: true); m.press(.down, typing: true)
        #expect(m.column == .search && m.highlightedResult == nil)
    }

    @Test func searchFromANewEventSavesIt() {
        let m = makeModelV4()
        let e = draft(m, title: "Lunch")
        m.focusColumnSearch()
        #expect(m.draft == nil && m.column == .search && m.event(id: e.id)?.title == "Lunch")
        m.endSearch()
        let empty = draft(m)
        m.focusColumnSearch()
        #expect(m.column == .search && m.event(id: empty.id) == nil)
    }

    /// SwiftUI gave the search field the keyboard when the column changed to a new event: the event was thrown away.
    @Test func theSearchFieldDoesNotStartASearchByItself() {
        let m = makeModelV4()
        let e = draft(m)
        m.searchFieldFocused(true); m.searchFieldFocused(false)
        #expect(m.column == .event(e.id) && m.draft?.id == e.id)
    }

    @Test func anEmptySearchFieldThatLosesTheKeyboardIsOver() {
        let m = makeModelV4()
        m.focusColumnSearch()
        #expect(m.column == .search)
        m.overlay = .command
        m.searchFieldFocused(false)
        #expect(m.column == .search, "the command menu lies on top of it")
        m.overlay = nil
        m.searchFieldFocused(false)
        #expect(m.column == .agenda)
        m.setColumnQuery("walk"); m.searchFieldFocused(false)
        #expect(m.columnSearching)
    }

    @Test func deletingAResultEndsAtTheAgenda() {
        let m = makeModelV4()
        m.setColumnQuery("walk")
        m.press(.enter, typing: true)
        let e = m.selectedEvent!
        m.delete(e, span: .this)
        #expect(m.column == .agenda && m.keyState() == .rest)
        m.setColumnQuery("walk")
        #expect(!m.columnResults.flatMap(\.events).contains { $0.id == e.id })
    }

    @Test func leavingTheSearchDoesNotKeepKeysWaitingForItsField() {
        let m = makeModelV4()
        m.focusColumnSearch()
        m.keyWait = KeyWait(from: nil, until: .infinity)
        m.run(.today)
        #expect(m.column == .search, "the search goes on under the menu's command")
        m.endSearch()
        #expect(m.keyWait == nil)
    }

    /// ⌥→ in day view takes a new event without a title to the next day; it used to be dropped there.
    @Test func optionArrowsTakeANewEventToAnotherDay() {
        let m = makeModelV4()
        m.setMode(.day)
        let e = m.createEvent(start: m.math.date(on: m.visibleStart, minutes: 600), end: m.math.date(on: m.visibleStart, minutes: 660))!
        m.nudgeSelected(dx: 1, dy: 0)
        #expect(m.draft?.id == e.id && m.selectedEventID == e.id && m.visibleStart == m.math.startOfDay(m.math.addDays(e.start, 1)))
        m.setMode(.custom(3))
        let next = draft(m, day: 0)
        for _ in 0..<3 { m.nudgeSelected(dx: 1, dy: 0) }
        #expect(m.draft?.id == next.id && m.visibleDays.last == m.math.startOfDay(m.draft!.start), "as far as needed")
    }

    @Test func escEndsANewAllDayEventThatIsStillDragged() {
        let m = makeModelV4(), d = m.visibleDays
        m.dragAllDay(anchor: d[1], to: d[1], begin: true)
        m.dragAllDay(anchor: d[1], to: d[2], begin: false)
        m.press(.escape)
        m.dragAllDay(anchor: d[1], to: d[3], begin: false)
        #expect(m.draft == nil && m.column == .agenda)
    }

    @Test func overASheetTheMenuBarKeepsItsKeys() {
        let m = makeModelV4()
        func taken(_ c: String, command: Bool) -> Bool { KeyRouter().handle(KeyInput(characters: c, command: command), typing: false, window: nil, model: m) }
        for o in [Overlay.settings, .shortcuts, .deleteRecurring(event(m, "Club committee").id)] {
            m.overlay = o
            for c in ["q", "h", "w", "m"] { #expect(!taken(c, command: true), "⌘\(c)") }
            #expect(taken("q", command: false) && taken("w", command: false) && m.overlay == o)
        }
    }

    /// The menu and the key are one action.
    @Test func goToTodayLeavesTheEventOpenAsTDoes() {
        let m = makeModelV4()
        let e = event(m, "Club committee")
        for id in [CommandID.today, .nextPeriod] {
            m.select(eventID: e.id)
            m.run(id)
            #expect(m.selectedEventID == e.id)
        }
    }

    @Test func searchOverTheDayListTakesTheKeys() {
        let m = makeModelV4()
        m.setMode(.month)
        m.openDayList(m.now)
        m.focusColumnSearch()
        #expect(m.keyState(typing: true) == .search)
    }

    /// Google answers late: the refused event waits as a block and does not take the search field away.
    @Test func aRefusedNewEventDoesNotEndTheSearch() {
        let m = makeModelV4()
        let e = draft(m, title: "Lunch")
        m.discardDraft()
        m.setColumnQuery("walk")
        m.restoreDraft(e, was: "temp")
        #expect(m.columnSearching && m.draft?.id == e.id)
    }

    // MARK: Cursor

    @Test func returnOpensOrCreatesAtTheCursor() {
        let m = makeModelV4()
        m.press(.down)
        #expect(m.gridCursor == .at(day: m.math.startOfDay(m.now), minute: m.math.minutesSinceMidnight(m.now)), "the first arrow only shows it, at now")
        m.placeCursor(day: m.visibleDays[3], minute: 3 * 60)
        m.press(.shiftDown); m.press(.shiftDown); m.press(.enter)
        #expect(m.draft.map { m.math.minutesSinceMidnight($0.start) } == 180 && m.draft?.durationMinutes == 90 && m.gridCursor == nil)
        m.press(.escape)
        #expect(m.gridCursor == GridCursor(day: m.visibleDays[3], start: 180, end: 270), "back at its slot")
        #expect(m.edits.undoStack.isEmpty && m.toast == nil, "nothing was typed")
        let e = event(m, "Club committee")
        m.placeCursor(day: e.start, minute: m.math.minutesSinceMidnight(e.start))
        m.press(.enter)
        #expect(m.selectedEventID == e.id)
    }

    @Test func theCursorTakesTheGridAlongAndWaitsWhilePagedAway() {
        let m = makeModelV4()
        let start = m.visibleStart
        m.placeCursor(day: m.visibleDays[6], minute: 600)
        m.press(.right)
        #expect(m.visibleStart == m.math.addDays(start, 1) && m.visibleCursor?.day == m.visibleDays[6])      // only as far as needed
        m.next()
        #expect(m.keyState() == .rest)
        m.previous()
        #expect(m.visibleCursor != nil)
        m.setMode(.month)
        m.placeCursor(day: m.visibleDays[0], minute: 0)
        #expect(m.visibleCursor != nil, "a day of the month before, in the first row")
        m.placeCursor(day: m.math.addDays(start, 7), minute: 0); m.press(.down); m.press(.enter)
        #expect(m.draft?.isAllDay == true && m.draft.map { m.math.daysBetween(start, $0.start) } == 14)
    }

    // MARK: New event, undo

    @Test func aDiscardedEventComesBackWithUndo() {
        let m = makeModelV4()
        _ = draft(m, title: "Lunch")
        m.edits.newMeet.insert(m.draft!.id)
        m.press(.escape, typing: true)
        #expect(m.draft == nil && m.toast?.undo == true)
        m.next()
        m.undo()
        #expect(m.draft?.title == "Lunch" && m.isDraftOpen && m.edits.newMeet == [m.draft!.id])
        #expect(m.visibleDays.contains { m.math.isSameDay($0, m.draft!.start) })
    }

    /// Keys would wait two seconds for a field that is not there.
    @Test func aTitleThatCannotChangeIsNotAskedFor() {
        let m = makeModelV4()
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.isWritable($0) && !m.editorCanEdit($0) }!
        m.select(eventID: e.id)
        m.press(.enter)
        #expect(!m.titleFocusPending)
    }

    @Test func aSavedNewEventStaysOpenWithoutTheKeyboard() {
        let m = makeModelV4()
        let e = draft(m, title: "Lunch")
        m.panelMenus.stop = .title
        let blur = m.blurTick
        m.returnInField()
        #expect(m.selectedEvent?.title == "Lunch" && m.draft == nil && m.blurTick > blur, "\(e.id)")
    }

    @Test func nudgingANewEventMovesOnlyTheDraft() {
        let m = makeModelV4()
        let e = draft(m, title: "Lunch")
        m.panelMenus.stop = .title
        m.press(.optionDown, typing: true)
        #expect(m.draft?.start == e.start.addingTimeInterval(900) && m.edits.undoStack.isEmpty)
    }

    // MARK: An open event

    @Test func anotherViewShowsTheOpenEventsDay() {
        let m = makeModelV4()
        let e = m.layout.timed[5].first!.event
        m.select(eventID: e.id)
        m.setMode(.day)
        #expect(m.selectedEventID == e.id && m.math.isSameDay(m.visibleStart, e.start))
        m.setMode(.week)
        m.setMode(.day, day: m.visibleDays[0])
        #expect(m.math.isSameDay(m.visibleStart, m.math.startOfWeek(e.start)), "a day that was asked for wins")
    }

    @Test func hidingTheCalendarOfTheOpenEventClosesIt() {
        let m = makeModelV4()
        let e = event(m, "Club committee")
        m.select(eventID: e.id)
        m.openPalette(.all)
        m.setPaletteQuery("hide " + m.calendarInfo(e.calendarID)!.title)
        let row = m.paletteRows.first { $0.section == "Calendars" }!
        #expect(row.kind == .calendar(m.calendarInfo(e.calendarID)!))
        m.run(row)
        #expect(m.hiddenCalendars == [e.calendarID] && m.column == .agenda && m.overlay == nil)
        m.openPalette(.all)
        #expect(m.paletteRows.contains { $0.title == "Show " + m.calendarInfo(e.calendarID)!.title })
    }

    // MARK: Midnight

    /// The Mac was open overnight, from Sunday to Monday: the calendar still showed last week.
    @Test func aViewLeftOnTodayFollowsTheDay() {
        let m = makeModelV4(), monday = m.math.addDays(m.math.startOfDay(m.now), 1)
        func day(_ n: Int) -> Date { m.math.addDays(monday, n) }
        m.setNow(monday)
        #expect(m.visibleStart == monday)
        // scrolled away and back it is still the week of today; an open event holds it, and it follows once that is closed
        m.next(); m.previous()
        m.setNow(day(7).addingTimeInterval(-60))
        m.placeCursor(day: monday, minute: 0)
        m.setNow(day(7))
        #expect(m.visibleStart == monday, "nothing moves under the cursor")
        m.press(.escape); m.setNow(day(8))
        #expect(m.visibleStart == day(7))
        m.previous()
        m.setNow(day(14))
        #expect(m.visibleStart == monday, "a week you went to stays")
    }

    // MARK: Sync (HORION-57)

    @Test func anAccountThatDoesNotSyncSaysSo() async throws {
        final class Answer: @unchecked Sendable { var fails = true }
        let answer = Answer(), good = DemoGoogleServer().client
        let m = AppModel(store: CompositeStore(base: DemoStore()), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        #expect(m.syncNote == nil)
        let g = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: FakeHTTPClient { answer.fails ? (Data(), 403) : good.handler($0) }, token: { "t" }),
                            zone: m.math.timeZone, cacheURL: nil)
        m.services.google.composite?.add(g)
        #expect(m.syncNote == .syncing, "its calendars never came")
        func sync() async throws {
            g.sync()
            for _ in 0..<2000 where !m.services.google.isIdle { try await Task.sleep(nanoseconds: 2_000_000) }
            m.storeChanged()
        }
        try await sync()
        #expect(m.syncNote == .behind && m.accountsBehind.map(\.email) == [DemoGoogleServer.email])
        answer.fails = false
        try await sync()
        #expect(m.syncNote == nil)
    }
}
