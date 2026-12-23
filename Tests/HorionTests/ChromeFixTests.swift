import Testing
import Foundation
@testable import Horion
@testable import HorionKit

/// A store that cannot read other people's calendars (EventKit's position), backed by the demo data.
@MainActor
final class OwnCalendarsOnlyStore: CalendarStore {
    let base = DemoStore()
    var accounts: [CalendarAccount] { base.accounts }
    var teammates: [Teammate] { base.teammates }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { base.defaultCalendarID }
    var canEditParticipants: Bool { false }
    var onChange: (() -> Void)?
    func requestAccess() async {}
    func refresh() {}
    func events(in range: DateInterval) -> [CalendarEvent] { base.events(in: range) }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { try base.create(event, notify: notify) }
    func update(_ event: CalendarEvent, base from: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent {
        try base.update(event, base: from, span: span, notify: notify, done: done)
    }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { try base.delete(event, span: span, notify: notify) }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { base.occurrence(of: event, after: after) }
    var seriesChange: UUID? { base.seriesChange }
    func undoSeries(_ change: UUID) -> Bool { base.undoSeries(change) }
}

/// The demo data with one calendar changed: Family read-only (a subscribed calendar) by default, or hidden at launch.
@MainActor
final class TweakedCalendarStore: CalendarStore {
    let base = DemoStore()
    let calendarID: String
    let change: (inout CalendarInfo) -> Void
    init(_ calendarID: String = DemoDataV4.family, change: @escaping (inout CalendarInfo) -> Void = { $0.isWritable = false }) {
        self.calendarID = calendarID; self.change = change
    }
    var accounts: [CalendarAccount] {
        base.accounts.map { a in
            var a = a
            a.calendars = a.calendars.map { c in var c = c; if c.id == calendarID { change(&c) }; return c }
            return a
        }
    }
    var teammates: [Teammate] { base.teammates }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { base.defaultCalendarID }
    var canEditParticipants: Bool { true }
    var onChange: (() -> Void)?
    func requestAccess() async {}
    func refresh() {}
    func events(in range: DateInterval) -> [CalendarEvent] { base.events(in: range) }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { base.teammateEvents(email, in: range) }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { try base.create(event, notify: notify) }
    func update(_ event: CalendarEvent, base from: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent {
        try base.update(event, base: from, span: span, notify: notify, done: done)
    }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { try base.delete(event, span: span, notify: notify) }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { base.occurrence(of: event, after: after) }
    var seriesChange: UUID? { base.seriesChange }
    func undoSeries(_ change: UUID) -> Bool { base.undoSeries(change) }
}

@MainActor
@Suite("Chrome fixes")
struct ChromeFixTests {
    func pick(_ m: AppModel, _ title: String, day: Int) -> CalendarEvent {
        m.layout.timed[day].first { $0.event.title == title }!.event
    }

    @Test func tabFromNothingStartsAtTheNextEvent() {
        let m = makeModel()
        m.press(.tab)
        let e = m.selectedEvent
        #expect(e != nil && e!.end > m.now)
        m.press(.backTab)
        #expect(m.selectedEventID != e?.id)
        m.press(.tab)
        #expect(m.selectedEventID == e?.id)
    }

    @Test func arrowsWalkTheSelectionInsteadOfThePeriod() {
        let m = makeModel()
        let start = m.visibleStart
        let club = pick(m, "Club committee", day: 3)
        m.select(eventID: club.id)
        m.press(.right)
        #expect(m.visibleStart == start)
        #expect(m.selectedEvent.map { m.math.daysBetween(club.start, $0.start) } == 1)
        m.press(.left)
        m.press(.up)
        #expect(m.selectedEvent.map { $0.start <= club.start && m.math.isSameDay($0.start, club.start) } == true)
        m.deselect()
        m.press(.right)
        #expect(m.visibleStart == start && m.gridCursor != nil, "without an event the arrows move the cursor, they do not page")
    }

    /// An arrow that walks the selection out of the week takes the week along, both ways (the old version of this test picked a
    /// neighbour inside the week and asserted nothing).
    @Test func selectionLeavingThePeriodTakesThePeriodAlong() throws {
        let m = makeModel()
        let start = m.visibleStart
        let sunday = pick(m, "Long run", day: 6)
        var monday = sunday
        monday.id = "guard.next-monday"; monday.seriesID = nil; monday.recurrence = nil; monday.title = "Next Monday"
        monday.start = m.math.addDays(sunday.start, 1); monday.end = m.math.addDays(sunday.end, 1)
        try m.store.create(monday, notify: false)
        #expect(!m.visibleDays.contains { m.math.isSameDay($0, monday.start) })
        m.select(eventID: sunday.id)
        m.press(.right)
        #expect(m.selectedEventID == monday.id)
        #expect(m.visibleStart == m.math.addDays(start, 1))      // only as far as needed
        #expect(m.visibleDays.contains { m.math.isSameDay($0, monday.start) })
        m.press(.left)
        #expect(m.selectedEventID == sunday.id)
        #expect(m.visibleStart == m.math.addDays(start, 1))      // Sunday is on screen: nothing moves
    }

    @Test func optionArrowsMoveWithUndo() {
        let m = makeModel()
        let club = pick(m, "Club committee", day: 3)
        m.select(eventID: club.id)
        m.press(.optionDown)
        #expect(m.selectedEvent?.start == club.start.addingTimeInterval(15 * 60))
        #expect(m.toast?.undo == true)
        m.press(.optionRight)
        #expect(m.selectedEventID == club.id)
        #expect(m.selectedEvent.map { m.math.daysBetween(club.start, $0.start) } == 1)
        m.undo(); m.undo()
        #expect(m.event(id: club.id)?.start == club.start)
    }

    @Test func optionArrowsRespectReadOnly() {
        let m = AppModel(store: TweakedCalendarStore(), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        let e = m.layout.timed[3].first { $0.event.title == "Lunch" }!.event
        m.select(eventID: e.id)
        m.press(.optionRight)
        #expect(m.event(id: e.id)?.start == e.start)
        #expect(m.toast?.text == "This calendar is read-only")
    }

    @Test func returnEditsTheTitle() {
        let m = makeModel()
        m.select(eventID: pick(m, "Club committee", day: 3).id)
        let tick = m.focusTitleTick
        m.press(.enter)
        #expect(m.titleFocusPending && m.focusTitleTick > tick)
    }

    @Test func meetWithOnlyWhereOtherCalendarsCanBeRead() {
        let o = LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"])
        let m = AppModel(store: OwnCalendarsOnlyStore(), options: o, persist: false)
        m.openPalette(.all)
        #expect(!m.paletteRows.contains { if case .command(let c) = $0.kind { return c.id == .meetWith }; return false })
        m.overlay = nil
        m.handle(.meetWith)
        #expect(m.overlay == nil && m.toast?.text == AppModel.meetWithUnavailable)
        m.openPalette(.meet)
        #expect(m.chromeState.paletteMode == .all)
        #expect(!ShortcutsSheet.groups(meetWith: false).flatMap(\.1).contains { $0.1 == "Meet with" })

        let demo = makeModel()
        demo.openPalette(.all)
        #expect(demo.paletteRows.contains { if case .command(let c) = $0.kind { return c.id == .meetWith }; return false })
    }

    @Test func bareCharactersAreSwallowed() {
        #expect(KeyRouter.isBareCharacter(KeyInput(characters: "p")))
        #expect(KeyRouter.isBareCharacter(KeyInput(characters: " ")))
        #expect(!KeyRouter.isBareCharacter(KeyInput(characters: "p", command: true)))
        #expect(!KeyRouter.isBareCharacter(KeyInput(characters: "p", option: true)))
        #expect(!KeyRouter.isBareCharacter(KeyInput(characters: "\r")))
        #expect(!KeyRouter.isBareCharacter(KeyInput(characters: "\u{F704}")))   // F1
    }
}
