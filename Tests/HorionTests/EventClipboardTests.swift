import Testing
import Foundation
import HorionKit
@testable import Horion

@MainActor
@Suite("Duplicate, copy, paste")
struct EventClipboardTests {
    func find(_ m: AppModel, _ title: String) throws -> CalendarEvent { try #require(m.store.searchCorpus(around: m.now).first { $0.title == title }) }
    func all(_ m: AppModel, _ title: String) -> [CalendarEvent] { m.store.searchCorpus(around: m.now).filter { $0.title == title }.sorted { $0.start < $1.start } }
    func key(_ c: String) -> KeyInput { KeyInput(characters: c, command: true) }
    func press(_ m: AppModel, _ c: String, typing: Bool = false) -> Bool { KeyRouter().handle(key(c), typing: typing, window: nil, model: m) }

    @Test func theDemoLeavesTheRealClipboardAlone() {
        #expect(makeModelV4().pasteboard.name != .general)
        #expect(AppModel(store: DemoStore(), options: LaunchOptions(), persist: false).pasteboard.name == .general)
    }

    @Test func duplicateIsOneNewEventAndUndoRemovesIt() throws {
        let m = makeModelV4()
        let e = try find(m, "Cinema")
        m.select(eventID: e.id)
        #expect(press(m, "d"))
        let two = all(m, "Cinema")
        #expect(two.count == 2 && two[0].start == two[1].start && two[0].end == two[1].end && two[0].calendarID == two[1].calendarID)
        #expect(m.selectedEventID != e.id && two.contains { $0.id == m.selectedEventID })
        m.undo()
        #expect(all(m, "Cinema").map(\.id) == [e.id])
    }

    /// The guests of a copy wait for "Send update": nobody hears about it, and undo leaves nothing held.
    @Test func guestsOfACopyAreNotInvitedUntilSent() throws {
        let store = DemoStore()
        let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        let e = try find(m, "Flat dinner")
        m.duplicateEvent(e)
        let id = try #require(m.selectedEventID), copy = try #require(all(m, "Flat dinner").first { $0.id == id })
        #expect(copy.attendees.isEmpty && store.notices.allSatisfy { !$0.notify })
        let held = try #require(m.edits.unsent[id]).edited
        #expect(held.iAmOrganizer && Set(held.attendees.map(\.email)) == Set(e.attendees.map(\.email)))
        #expect(held.attendees.filter { !$0.isMe }.allSatisfy { $0.status == .needsAction })
        #expect(copy.conferencing != e.conferencing, "a Meet link belongs to one event")
        m.undo()
        #expect(m.edits.unsent.isEmpty && all(m, "Flat dinner").count == 1)
    }

    @Test func aCopyOfASeriesIsOneEvent() throws {
        let m = makeModelV4()
        let e = try #require(m.store.searchCorpus(around: m.now).first { $0.seriesID != nil })
        let c = try #require(m.copyParts(of: e, at: e.start)?.event)
        #expect(c.seriesID == nil && c.recurrence == nil && c.externalID == nil && c.id != e.id && c.status == .confirmed)
    }

    /// Paste: at the cursor; without one on the same weekday of the week on screen, at the event's own time.
    @Test func pasteGoesToTheCursorOrTheSameWeekday() throws {
        let m = makeModelV4()
        let e = try find(m, "Cinema")
        m.select(eventID: e.id)
        #expect(press(m, "c"))
        m.deselect(); m.next()
        #expect(press(m, "v"))
        #expect(all(m, "Cinema").last?.start == m.math.addDays(e.start, 7))
        m.deselect()
        let slot = m.math.date(on: m.visibleDays[1], minutes: 9 * 60 + 30)
        m.placeCursor(day: slot, minute: 9 * 60 + 30)
        #expect(press(m, "v"))
        let p = try #require(all(m, "Cinema").first { $0.start == slot })
        #expect(p.end.timeIntervalSince(p.start) == e.end.timeIntervalSince(e.start))
    }

    @Test func cutDeletesAndPasteBringsItBack() throws {
        let m = makeModelV4()
        let e = try find(m, "Cinema")
        m.select(eventID: e.id)
        #expect(press(m, "x") && all(m, "Cinema").isEmpty)
        #expect(press(m, "v") && all(m, "Cinema").map(\.start) == [e.start])
    }

    /// In a text field the keys are the field's, and with nothing selected ⌘C is not Horion's.
    @Test func textFieldsKeepTheirKeys() throws {
        let m = makeModelV4()
        m.select(eventID: try find(m, "Cinema").id)
        for c in ["c", "x", "v", "d"] { #expect(ShortcutResolver.resolve(key(c), textFocused: true) == nil) }
        m.deselect()
        #expect(!m.handle(.copy) && !m.handle(.duplicate) && m.copiedEvent == nil)
    }

    @Test func theMenuOffersOnlyWhatWorks() throws {
        let store = DemoStore()
        let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--fixture", "v4", "--freeze-clock"]), persist: false)
        let e = try find(m, "Cinema")
        #expect(m.clickMenu(e).map(\.title) == ["Duplicate", "Copy", "Cut", "Delete"] && m.selectedEventID == e.id)
        store.makeReadOnly(e.calendarID)
        #expect(m.eventMenu(e).map(\.title) == ["Duplicate", "Copy"])
        #expect(m.copyParts(of: e, at: e.start)?.event.calendarID != e.calendarID, "a copy of a read-only event goes to a calendar of mine")
        let day = m.visibleDays[0]
        #expect(m.emptyMenu(at: m.math.date(on: day, minutes: 600)).map(\.title) == ["New event at 10:00"])
        m.copyEvent(e)
        let menu = m.emptyMenu(at: day, allDay: true)
        #expect(menu.map(\.title) == ["New all-day event", "Paste \u{201C}Cinema\u{201D}"])
        menu[1].run()
        #expect(all(m, "Cinema").first?.start == m.math.date(on: day, minutes: m.math.minutesSinceMidnight(e.start)))
    }

    /// ⌥ while dragging: the event stays, a copy goes to the new time.
    @Test func optionDragCopies() throws {
        let m = makeModelV4()
        let p = try #require(m.flatTimed.first { $0.event.title == "Cinema" }), r = m.gridGeometry.rect(for: p)
        let from = CGPoint(x: r.midX, y: r.minY + 10), to = CGPoint(x: r.midX, y: r.minY + 10 - m.gridGeometry.hourHeight)
        m.gridMouseDown(from)
        m.gridMouseDragged(to, option: true)
        #expect(m.gridDay(m.visibleDays[p.dayIndex]).events.contains { $0.event.id == p.event.id }, "the original stays on the grid during the drag")
        m.gridMouseUp(to, option: true)
        #expect(all(m, "Cinema").map(\.start) == [p.event.start.addingTimeInterval(-3600), p.event.start])
    }

    /// Google refused the copy: the draft comes back without its guests, and nothing stays held (it would block Quit).
    @Test func aRefusedCopyLeavesNothingHeld() throws {
        let m = makeModelV4()
        m.duplicateEvent(try find(m, "Flat dinner"))
        let id = try #require(m.selectedEventID), copy = try #require(m.edits.unsent[id]).base
        m.restoreDraft(copy, was: id)
        #expect(m.edits.unsent.isEmpty && m.draft?.title == "Flat dinner" && m.draft?.attendees.isEmpty == true)
    }

    /// Delete, then undo: the copy is back as it was saved, without guests who were never invited.
    @Test func undoOfADeletedCopyKeepsItsGuestsOut() throws {
        let m = makeModelV4()
        let e = try find(m, "Flat dinner")
        m.duplicateEvent(e)
        let id = try #require(m.selectedEventID)
        m.deleteWithGuests(id, notify: false)
        #expect(m.edits.unsent.isEmpty && all(m, "Flat dinner").count == 1)
        m.undo()
        #expect(all(m, "Flat dinner").first { $0.id != e.id }?.attendees.isEmpty == true)
    }

    /// A search result far from the days on screen: cut deletes it too.
    @Test func cutWorksOnAnEventThatIsNotOnScreen() throws {
        let m = makeModelV4()
        let e = CalendarEvent(id: "far", calendarID: DemoDataV4.personal, title: "Far", start: m.math.addDays(m.now, 90), end: m.math.addDays(m.now, 90).addingTimeInterval(3600))
        try m.store.create(e, notify: false)
        m.cutEvent(e)
        #expect(all(m, "Far").isEmpty && m.copiedEvent?.id == "far")
    }

    /// Join on a copy with held guests opens the link Google made, not the request for one.
    @Test func aHeldCopyGetsItsNewMeetLink() throws {
        var c = try find(makeModelV4(), "Flat dinner"); c.conferencing = GoogleMapping.newMeetLink
        var held = UnsentEdit(base: c, edited: c)
        let early = held.followMeetLink(c)
        c.conferencing = "https://meet.google.com/abc-defg-hij"
        let late = held.followMeetLink(c)
        #expect(!early && late && held.edited.conferencing == c.conferencing && held.base.conferencing == c.conferencing)
    }

    /// ⇧⌘C, also while typing.
    @Test func freeTimesOfTheDaysOnScreen() throws {
        let m = makeModelV4()
        #expect(KeyRouter().handle(KeyInput(characters: "C", command: true, shift: true), typing: true, window: nil, model: m))
        let said = try #require(m.toast?.text)
        #expect(said.hasPrefix("Copied the free times of "))
        // a hidden calendar takes no time: with all of them hidden every working day is free
        for c in m.store.allCalendars { m.settings.calendarShown[c.id] = false }
        m.storeChanged()
        m.step(1)
        m.copyFreeTimes()
        #expect(m.toast?.text == "Copied the free times of 5 days")
        m.step(-2)
        m.copyFreeTimes()
        #expect(m.toast?.text == "No free time on these days")
    }
}
