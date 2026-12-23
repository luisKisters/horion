import Testing
import Foundation
import HorionKit
@testable import Horion

/// v4 Phase 6: the right column's search field, its results, the useful shortcuts, the sidebar account names.
@MainActor
@Suite("Chrome v4")
struct ChromeV4Tests {
    @Test func slashFocusesTheColumnSearch() {
        let m = makeModelV4()
        #expect(!m.chromeState.searchFocused)
        let tick = m.chromeState.searchFocusTick
        #expect(m.handle(ShortcutResolver.resolve(KeyInput(characters: "/", keyCode: 44), textFocused: false)!))
        #expect(m.chromeState.searchFocused && m.chromeState.searchFocusTick == tick + 1)
        #expect(m.overlay == nil, "/ no longer opens the command menu")
    }

    @Test func commandFAndTheCommandMenuFocusTheField() {
        let m = makeModelV4()
        #expect(ShortcutResolver.resolve(KeyInput(characters: "f", keyCode: 3, command: true), textFocused: true) == .searchEvents)
        m.openPalette(.all)
        m.run(.searchEvents)
        #expect(m.overlay == nil && m.chromeState.searchFocused)
    }

    @Test func aQueryShowsResultsGroupedByDay() {
        let m = makeModelV4()
        #expect(!m.columnSearching && m.columnResults.isEmpty)
        m.setColumnQuery("walk")
        #expect(m.columnSearching)
        let groups = m.columnResults
        #expect(groups.map { m.math.day($0.day) } == [28, 30, 1, 4])
        #expect(groups.allSatisfy { g in g.events.allSatisfy { $0.title == "Evening walk" && m.math.isSameDay($0.start, g.day) } })
        m.setColumnQuery("   ")
        #expect(!m.columnSearching && m.columnResults.isEmpty)
    }

    @Test func returnOpensTheFirstResultAndEscClearsTheQuery() {
        let m = makeModelV4()
        m.setColumnQuery("walk")
        m.chromeState.searchFocused = true
        m.openFirstColumnResult()
        #expect(m.selectedEvent?.title == "Evening walk" && m.math.day(m.selectedEvent!.start) == 28)
        #expect(!m.chromeState.searchFocused && m.chromeState.columnQuery == "walk")
        #expect(m.handle(.escape) && m.selectedEventID == nil && m.columnSearching)
        #expect(m.handle(.escape) && !m.columnSearching && m.chromeState.columnQuery.isEmpty)
    }

    @Test func theCommandMenuKeepsTheColumnQuery() {
        let m = makeModelV4()
        m.setColumnQuery("walk")
        m.openPalette(.all)
        m.setPaletteQuery("flat")
        m.overlay = nil
        #expect(m.searchText == "walk" && m.columnResults.count == 4)
    }

    /// v8 decision C: the right column has no shortcut list; the shortcuts stay behind ⌘K and ?.
    @Test func shortcutsStayBehindCommandKAndQuestionMark() {
        let m = makeModelV4()
        m.handle(.commandMenu)
        #expect(m.overlay == .command)
        m.overlay = nil
        m.handle(.showShortcuts)
        #expect(m.overlay == .shortcuts)
        m.overlay = nil
    }

    /// ⌘B and the header's button: a closed column opens for an event or the search, and closes again with it.
    @Test func aClosedColumnOpensForAnEventAndClosesWithIt() {
        let m = makeModelV4()
        m.handle(.toggleRightColumn)
        #expect(!m.rightColumnVisible)
        let e = m.layout.timed.flatMap { $0 }.first?.event.id
        m.select(eventID: e)
        #expect(m.rightColumnVisible)
        m.deselect()
        #expect(!m.rightColumnVisible)
        m.focusColumnSearch()
        #expect(m.rightColumnVisible)
        m.setColumnQuery("walk")
        m.openFirstColumnResult()
        #expect(m.handle(.escape) && m.rightColumnVisible, "the results are still in it")
        #expect(m.handle(.escape) && !m.rightColumnVisible)
    }

    @Test func typingASearchKeepsTheColumnThatOpenedForAnEvent() {
        let m = makeModelV4()
        m.toggleRightColumn()
        m.select(eventID: m.layout.timed.flatMap { $0 }.first?.event.id)
        m.focusColumnSearch()
        m.setColumnQuery("w")
        #expect(m.rightColumnVisible && m.selectedEventID == nil && m.columnSearching)
        m.clearColumnSearch()
        #expect(!m.rightColumnVisible)
    }

    @Test func closingTheColumnClosesWhatIsInIt() {
        let m = makeModelV4()
        m.setColumnQuery("walk")
        m.openFirstColumnResult()
        m.toggleRightColumn()
        #expect(!m.rightColumnVisible && m.selectedEventID == nil && !m.columnSearching)
        m.toggleRightColumn()
        #expect(m.rightColumnVisible && m.selectedEventID == nil)
        // opened by hand: it stays when an event closes
        m.select(eventID: m.layout.timed.flatMap { $0 }.first?.event.id)
        m.deselect()
        #expect(m.rightColumnVisible)
    }

    @Test func aNarrowWindowClosesTheColumnAndAWideOneBringsItBack() {
        let m = makeModelV4()
        m.setNarrow(true)
        #expect(!m.rightColumnVisible)
        m.toggleRightColumn()
        #expect(m.handle(.escape) && !m.rightColumnVisible, "Esc closes the column that covers the calendar")
        m.setNarrow(false)
        #expect(m.rightColumnVisible)
        m.toggleRightColumn()
        m.setNarrow(true); m.setNarrow(false)
        #expect(!m.rightColumnVisible, "closed by hand stays closed")
        // an event that is open across the change does not decide it
        let e = m.layout.timed.flatMap { $0 }.first?.event.id
        m.select(eventID: e); m.setNarrow(true); m.deselect(); m.setNarrow(false)
        #expect(!m.rightColumnVisible)
        m.toggleRightColumn()
        m.setNarrow(true); m.select(eventID: e); m.setNarrow(false); m.deselect()
        #expect(m.rightColumnVisible)
    }

    @Test func theAgendaListsTomorrow() throws {
        let m = makeModelV4()
        let day = m.math.addDays(m.math.startOfDay(m.now), 1)
        func add(_ title: String, _ hour: Int, allDay: Bool = false) throws {
            let s = m.math.date(on: day, minutes: hour * 60)
            _ = try m.store.create(CalendarEvent(calendarID: DemoDataV4.family, title: title, start: s, end: s.addingTimeInterval(3600), isAllDay: allDay))
        }
        try add("B", 11); try add("A", 9); try add("C", 0, allDay: true)
        #expect(m.panelState.today.tomorrow.map(\.title) == ["A", "B"])
    }

    @Test func calendarsPopoverByKeyboard() {
        let m = makeModelV4()
        let first = m.store.allCalendars[0].id
        func press(_ code: UInt16) { _ = KeyRouter.shared.handle(KeyInput(characters: "", keyCode: code), typing: false, window: nil, model: m) }
        m.openCalendars()
        press(ShortcutResolver.keyDown); press(ShortcutResolver.keyReturn)
        #expect(m.hiddenCalendars == [first])
        press(ShortcutResolver.keyUp); press(ShortcutResolver.keyReturn)
        #expect(m.overlay == .settings)
        m.openCalendars()
        press(ShortcutResolver.keyEscape)
        #expect(m.overlay == nil)
    }

    /// ⌘J joins the call of the running event, else the next one's, as the right column's Join buttons show.
    @Test func commandJJoinsTheLeadCall() {
        let m = makeModelV4()
        m.setNow(m.math.date(on: m.math.startOfDay(m.now), minutes: 18 * 60 + 40))
        #expect(ShortcutResolver.resolve(KeyInput(characters: "j", command: true), textFocused: true) == .joinCall)
        #expect(m.leadCallEvent?.title == "Flat dinner")     // (not run here: outside a headless run it opens the browser)
        m.setNow(m.math.date(on: m.math.startOfDay(m.now), minutes: 23 * 60 + 50))
        #expect(m.leadCallEvent == nil && !m.handle(.joinCall), "no call: the key is not consumed")
    }
}
