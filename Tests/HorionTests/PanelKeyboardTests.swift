import Testing
import Foundation
import HorionKit
@testable import Horion

/// design/mockup-v20 round 1: the event panel by keyboard (Flat Tab, menus by arrows, Option + letter).
@MainActor
@Suite("Panel keyboard")
struct PanelKeyboardTests {
    let r = KeyRouter()
    func key(_ m: AppModel, _ c: String, _ code: UInt16, shift: Bool = false, option: Bool = false, typing: Bool = false) -> Bool {
        r.handle(KeyInput(characters: c, keyCode: code, option: option, shift: shift), typing: typing, window: nil, model: m)
    }
    func tab(_ m: AppModel, shift: Bool = false, typing: Bool = false) -> Bool { key(m, "\t", ShortcutResolver.keyTab, shift: shift, typing: typing) }
    func open(_ m: AppModel) -> CalendarEvent {
        let e = m.layout.timed.flatMap { $0 }.map(\.event).first { m.editorCanEdit($0) && !$0.isAllDay }!
        m.select(eventID: e.id)
        return e
    }

    @Test func tabGoesThroughEveryStopAndWraps() {
        let m = makeModelV4()
        _ = open(m)
        let stops = m.panelStops
        #expect(stops.first == .title && stops.contains(.allDay) && stops.contains(.calendar) && stops.contains(.more))
        m.focusPanelStop(.title)
        var seen: [PanelStop] = [.title]
        for _ in 1..<stops.count {
            #expect(tab(m, typing: m.panelMenus.stop?.isText == true))
            seen.append(m.panelMenus.stop!)
        }
        #expect(seen == stops)
        #expect(tab(m, typing: m.panelMenus.stop?.isText == true))
        #expect(m.panelMenus.stop == .title && m.panelMenus.focusRequest == .title, "Tab past the last stop wraps to the title")
        #expect(tab(m, shift: true, typing: true))
        #expect(m.panelMenus.stop == stops.last)
    }

    @Test func spaceFlipsAllDayAndEscLeavesTheStop() {
        let m = makeModelV4()
        let e = open(m)
        m.focusPanelStop(.allDay)
        #expect(m.panelMenus.open == .datePicker, "the switch is in the date's menu")
        #expect(key(m, " ", 49))
        #expect(m.selectedEvent?.isAllDay == !e.isAllDay)
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape))
        #expect(m.panelMenus.open == nil && m.selectedEventID == e.id, "the first Esc closes the menu")
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape))
        #expect(m.panelMenus.stop == nil && m.selectedEventID == e.id, "the next one only takes the ring off")
    }

    @Test func menusOpenAndPickByKeyboard() throws {
        let m = makeModelV4()
        let e = open(m)
        // the more menu: its rows show the values, Right opens one in its place, Left goes back
        m.focusPanelStop(.more)
        #expect(key(m, "\r", ShortcutResolver.keyReturn) && m.panelMenus.open == .more && m.panelMenus.highlight == m.panelMenuChoices(.more).first?.key)
        m.panelMenus.highlight = "more:availability"
        #expect(key(m, "", ShortcutResolver.keyRight))
        #expect(m.panelMenus.open == .availability && m.panelMenus.highlight == "menu:avail:\(e.availability.rawValue)")
        #expect(key(m, "", ShortcutResolver.keyLeft) && m.panelMenus.open == .more && m.panelMenus.highlight == "more:availability")
        #expect(key(m, "\r", ShortcutResolver.keyReturn) && key(m, "", ShortcutResolver.keyDown) && key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.panelMenus.open == nil && m.selectedEvent?.availability != e.availability && m.panelMenus.stop == .more)
        #expect(m.panelStops.contains(.busy), "Free is not the default: it has a row now")

        let cals = m.store.accounts.flatMap(\.calendars).filter(\.isWritable)
        try #require(cals.count > 1)
        m.focusPanelStop(.calendar)
        #expect(key(m, "", ShortcutResolver.keyDown))
        #expect(m.panelMenus.open == .calendar && m.panelMenus.highlight == "menu:cal:\(e.calendarID)")
        #expect(key(m, "", ShortcutResolver.keyDown))
        #expect(key(m, " ", 49))
        #expect(m.selectedEvent?.calendarID != e.calendarID && m.panelMenus.open == nil)

        // Esc closes a menu and keeps the stop; Tab closes it and moves on
        m.focusPanelStop(.busy)
        #expect(key(m, " ", 49) && m.panelMenus.open == .availability)
        #expect(key(m, "\u{1b}", ShortcutResolver.keyEscape))
        #expect(m.panelMenus.open == nil && m.panelMenus.stop == .busy)
        #expect(key(m, " ", 49) && tab(m))
        #expect(m.panelMenus.open == nil && m.panelMenus.stop != .busy)
    }

    @Test func aMenuOpenedWithAClickTakesTheArrows() {
        let m = makeModelV4()
        let e = open(m)
        m.openPanelMenu(.more)
        #expect(m.panelMenus.stop == nil && key(m, "", ShortcutResolver.keyDown) && m.panelMenus.highlight == m.panelMenuChoices(.more).first?.key)
        #expect(m.selectedEventID == e.id, "the arrow did not walk the grid")
    }

    @Test func remindersByKeyboard() {
        let m = makeModelV4()
        _ = open(m)
        m.focusPanelStop(.more)
        m.openPanelMenuByKeyboard(.reminders)
        m.panelMenus.highlight = "menu:rem60"
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.selectedEvent?.reminders.contains(60) == true && m.panelMenus.open == .reminders, "the reminder menu stays open")
        #expect(m.panelStops.contains(.reminders), "no longer the calendar's default: it has a row")
    }

    /// The add strip: the row comes with the keyboard in its field, and goes again when it is left empty.
    @Test func addButtonsOpenTheirRow() {
        let m = makeModelV4()
        m.select(eventID: "v4.a1")      // Deep work: nothing but title and time
        m.focusPanelStop(.add(.location))
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.panelMenus.stop == .place && m.panelStops.contains(.place) && !m.panelStops.contains(.add(.location)))
        m.closeRow(.place)
        #expect(!m.panelStops.contains(.place) && m.panelStops.contains(.add(.location)))
        // a value keeps the row
        m.setLocationText("Hall")
        m.closeRow(.place)
        #expect(m.panelStops.contains(.place) && m.panelStops.contains(.maps))
        // an address typed into the guest field is a guest when the field is left
        m.addRow(.participants)
        m.guestQueryChanged("new.person@example.org")
        m.closeRow(.guest)
        #expect(m.selectedEvent?.attendees.map(\.email) == ["new.person@example.org"] && m.panelMenus.guestQuery.isEmpty)
    }

    /// The add button is gone after its menu made the row: the keyboard is on the row, not lost.
    @Test func theKeyboardFollowsToTheNewRow() {
        let m = makeModelV4()
        m.select(eventID: "v4.a1")
        m.focusPanelStop(.add(.repeats))
        #expect(key(m, "\r", ShortcutResolver.keyReturn) && m.panelMenus.open == .repeats)
        m.panelMenus.highlight = "rep:daily"
        #expect(key(m, "\r", ShortcutResolver.keyReturn))
        #expect(m.panelMenus.open == nil && m.panelMenus.stop == .repeats && m.panelStops.contains(.repeats))
        // Left goes back to the more menu only when the menu came from it
        m.updateSelected { $0.availability = .free }
        m.focusPanelStop(.busy)
        #expect(key(m, " ", 49) && key(m, "", ShortcutResolver.keyLeft) && m.panelMenus.open != .more)
    }

    @Test func deleteTakesAGuestOffNotTheEvent() {
        let m = makeModelV4()
        m.select(eventID: "v4.wg")
        let n = m.selectedEvent!.attendees.count
        guard let first = m.panelStops.first(where: { if case .person = $0 { true } else { false } }) else { Issue.record("no guest stop"); return }
        m.focusPanelStop(first)
        #expect(key(m, "\u{7f}", ShortcutResolver.keyDelete))
        #expect(m.selectedEvent?.attendees.count == n - 1 && m.overlay == nil && m.selectedUnsent != nil)
    }

    @Test func optionLetterJumpsOutsideTextFieldsOnly() {
        let m = makeModelV4()
        _ = open(m)
        #expect(key(m, "k", 40, option: true))
        #expect(m.panelMenus.stop == .calendar && m.panelMenus.open == .calendar)
        m.closePanelMenu()
        #expect(key(m, "l", 37, option: true))
        #expect(m.panelMenus.stop == .place, "from the row or its add button")
        // in a field Option types (@ is Option-L on a German keyboard)
        m.panelFieldFocusChanged(.guest)
        #expect(!key(m, "l", 37, option: true, typing: true))
        #expect(m.panelMenus.stop == .guest)
    }

    @Test func otherFocusLeavesTheKeysAlone() {
        let m = makeModelV4()
        _ = open(m)
        // no stop: Tab still selects the next event
        let before = m.selectedEventID
        #expect(tab(m))
        #expect(m.selectedEventID != before && m.panelMenus.stop == nil)
        // the search field has the keyboard
        m.focusPanelStop(.title)
        m.chromeState.searchFocused = true
        #expect(!tab(m, typing: true))
    }
}
