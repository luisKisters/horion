import Testing
import Foundation
import CoreGraphics
import HorionKit
@testable import Horion

/// HORION-19 and HORION-71: guests get an email only when that was chosen; a new event starts with its calendar's defaults.
@MainActor
@Suite("Guests and mail")
struct PanelGuestMailTests {
    func store(_ m: AppModel) -> DemoStore { m.store as! DemoStore }
    func stored(_ m: AppModel, _ id: String) -> CalendarEvent? { m.store.searchCorpus(around: m.now).first { $0.id == id } }
    func draft(_ m: AppModel, title: String = "Talk rehearsal", guests: Bool = true, allDay: Bool = false) -> CalendarEvent {
        let day = m.math.addDays(DemoDataV4.weekStart, 5), s = allDay ? day : m.math.date(on: day, minutes: 18 * 60)
        let d = m.createEvent(start: s, end: allDay ? m.math.addDays(day, 1) : s.addingTimeInterval(3600), allDay: allDay)!
        m.updateSelected { e in e.title = title; if guests { e.attendees = [Attendee(email: "theo.park@example.com", name: "Theo Park")] } }
        return d
    }
    func press(_ m: AppModel, _ code: UInt16, command: Bool = false) -> Bool {
        KeyRouter().handle(KeyInput(characters: "", keyCode: code, command: command), typing: false, window: nil, model: m)
    }

    @Test func aClickElsewhereAsksBeforeGuestsAreMailed() {
        for (choice, notify) in [(GuestChoice.send, true), (.quiet, false)] {
            let m = makeModelV4()
            let d = draft(m)
            m.select(eventID: "v4.wg")
            #expect(m.overlay == .inviteGuests(d.id) && stored(m, d.id) == nil && store(m).notices.isEmpty)
            m.chooseGuests(choice)
            #expect(m.overlay == nil && m.draft == nil && stored(m, d.id) != nil && m.selectedEventID == "v4.wg")
            #expect(store(m).notices.map(\.notify) == [notify])
        }
    }

    @Test func keepEditingGoesBackToTheEvent() {
        let m = makeModelV4()
        let d = draft(m)
        m.next()                    // another week: the same question
        #expect(m.overlay == .inviteGuests(d.id))
        #expect(press(m, ShortcutResolver.keyEscape))
        #expect(m.overlay == nil && m.selectedEventID == d.id && m.isDraftOpen && stored(m, d.id) == nil)
        #expect(m.visibleDays.contains { m.math.isSameDay($0, d.start) }, "back on its day")
        // the keyboard in the question: Left is Keep editing, Return takes it
        m.deselect()
        #expect(press(m, ShortcutResolver.keyLeft) && m.panelState.guestChoice == .back && press(m, ShortcutResolver.keyReturn))
        #expect(m.isDraftOpen && store(m).notices.isEmpty)
    }

    @Test func returnAsksAndTheButtonsDoNot() {
        let m = makeModelV4()
        let d = draft(m)
        m.submitDraft()
        #expect(m.overlay == .inviteGuests(d.id) && store(m).notices.isEmpty)
        m.overlay = nil
        #expect(press(m, ShortcutResolver.keyReturn, command: true))
        #expect(m.draft == nil && m.overlay == nil && store(m).notices.map(\.notify) == [true])
        _ = draft(m)
        m.activatePanelStop(.saveQuiet)
        #expect(m.draft == nil && store(m).notices.map(\.notify) == [true, false])
    }

    /// Every way out of a new event with guests in the key table and the column: the question comes, or nothing is saved.
    @Test func noWayOutMailsWithoutAChoice() {
        let asks: [(String, (AppModel) -> Void)] = [
            ("Return on a button", { $0.panelMenus.stop = nil; $0.press(.enter) }),
            ("Return in the title", { $0.panelMenus.stop = .title; if !$0.press(.enter, typing: true) { $0.returnInField() } }),
            ("search", { $0.focusColumnSearch() }),
            ("closing the column", { $0.toggleRightColumn() }),
            ("a click on empty grid", { m in
                let g = m.gridGeometry, p = CGPoint(x: 1.5 * g.dayWidth, y: g.yPos(180))
                m.gridMouseDown(p); m.gridMouseUp(p)
            }),
        ]
        for (name, leave) in asks {
            let m = makeModelV4()
            let d = draft(m)
            leave(m)
            #expect(m.overlay == .inviteGuests(d.id) && m.draft != nil && store(m).notices.isEmpty, "\(name)")
            m.press(.escape)
            #expect(m.overlay == nil && m.isDraftOpen && store(m).notices.isEmpty, "\(name)")
        }
        let m = makeModelV4()
        let d = draft(m)
        m.press(.escape)
        #expect(m.overlay == nil && m.draft == nil && stored(m, d.id) == nil && store(m).notices.isEmpty)
        m.undo()
        #expect(m.isDraftOpen && m.selectedEvent?.attendees.count == 1 && store(m).notices.isEmpty, "undo brings the event back, unsent")
    }

    @Test func aFailedSaveKeepsTheEventAndItsGuests() {
        let m = makeModelV4()
        let d = draft(m)
        store(m).failWrites = true
        m.deselect()
        m.chooseGuests(.send)
        #expect(m.overlay == nil && m.isDraftOpen && m.selectedEvent?.attendees.count == 1 && stored(m, d.id) == nil)
    }

    @Test func noQuestionWithoutGuestsOrWithoutMail() {
        let m = makeModelV4()
        let d = draft(m, guests: false)
        m.deselect()
        #expect(m.overlay == nil && stored(m, d.id) != nil)
        let k = makeModelV4()       // macOS Calendar cannot choose
        store(k).canSendUpdates = false
        let e = draft(k)
        k.deselect()
        #expect(k.overlay == nil && stored(k, e.id) != nil)
    }

    @Test func guestsWithoutATitleAreNotDropped() {
        let m = makeModelV4()
        let d = draft(m, title: "")
        m.deselect()
        #expect(m.overlay == .inviteGuests(d.id) && m.draft != nil)
    }

    /// An invitation deleted without a question must not mail its organizer or the guests.
    @Test func deletingAnInvitationTellsNobody() {
        let m = makeModelV4()
        m.select(eventID: "v4.d4")
        m.requestDeleteSelected()
        #expect(m.overlay == nil && stored(m, "v4.d4") == nil && store(m).notices.map(\.notify) == [false])
    }

    // MARK: Defaults

    @Test func aNewEventHasItsCalendarsDefaults() {
        let m = makeModelV4()
        _ = draft(m, guests: false)
        #expect(m.selectedEvent?.reminders == [10] && m.selectedEvent?.availability == .busy)
        m.setSelectedAllDay(true)
        #expect(m.selectedEvent?.reminders == [] && m.selectedEvent?.availability == .free)
        m.setSelectedAllDay(false)
        #expect(m.selectedEvent?.reminders == [10] && m.selectedEvent?.availability == .busy)
        // a value that was chosen stays
        m.toggleReminder(60)
        m.setSelectedAllDay(true)
        #expect(m.selectedEvent?.reminders == [10, 60])
    }

    @Test func googleFollowsTheCalendarWhenTheRemindersAreItsOwn() {
        let zone = TimeZone(identifier: "Europe/Berlin")!, s = Date(timeIntervalSince1970: 0)
        let own = [GReminder(minutes: 30), GReminder(method: "email", minutes: 60)]
        func sent(_ r: [Int], _ defaults: [GReminder]?) -> GReminders? {
            GoogleMapping.body(CalendarEvent(calendarID: "c", title: "A", start: s, end: s, reminders: r), zone: zone, defaults: defaults).reminders
        }
        #expect(sent([30], own) == GReminders(useDefault: true), "the email reminder of the calendar stays too")
        #expect(sent([10], own) == GReminders(useDefault: false, overrides: [GReminder(minutes: 10)]))
        #expect(sent([], nil) == GReminders(useDefault: false, overrides: []))
    }

    /// What is typed and not left yet goes with the save (it was lost before).
    @Test func aSaveTakesTheTypedFieldsAlong() {
        let m = makeModelV4()
        let d = draft(m, guests: false)
        m.guestQueryChanged("ann@example.com")
        m.panelMenus.pending = { _ = m.setSelectedEnd(20 * 60) }
        m.deselect()
        #expect(m.overlay == .inviteGuests(d.id), "the typed guest counts")
        m.chooseGuests(.quiet)
        #expect(stored(m, d.id)?.attendees.filter { !$0.isMe }.map(\.email) == ["ann@example.com"] && stored(m, d.id)?.durationMinutes == 120)
        // on a saved event: another event is opened
        m.select(eventID: "v4.a1")
        m.guestQueryChanged("bo@example.com")
        m.select(eventID: "v4.wg")
        #expect(m.event(id: "v4.a1")?.attendees.map(\.email) == ["bo@example.com"] && m.event(id: "v4.wg")?.attendees.contains { $0.email == "bo@example.com" } == false)
    }

    /// The button said "Save", so nobody can expect a mail.
    @Test func saveAsksForAGuestWhoIsStillBeingTyped() {
        let m = makeModelV4(), d = draft(m, guests: false)
        m.guestQueryChanged("ann@example.com")
        #expect(m.panelFoot(d) == .save)
        m.activatePanelStop(.save)
        #expect(m.overlay == .inviteGuests(d.id) && stored(m, d.id) == nil && store(m).notices.isEmpty)
        m.chooseGuests(.quiet)
        #expect(stored(m, d.id)?.attendees.filter { !$0.isMe }.map(\.email) == ["ann@example.com"] && store(m).notices.map(\.notify) == [false])
    }

    /// Dragged, pulled longer or moved with the keys: a meeting that somebody else organises keeps its time and says why.
    @Test func anInvitationKeepsItsTime() throws {
        let m = makeModelV4()
        let pe = try #require(m.layout.timed.flatMap { $0 }.first { m.isWritable($0.event) && !m.editorCanEdit($0.event) }), old = pe.event
        let r = m.gridGeometry.rect(for: pe), col = try #require(m.layout.timed.firstIndex { $0.contains { $0.event.id == old.id } })
        let x = (Double(col) + 0.5) * m.gridGeometry.dayWidth
        for y in [r.midY, r.maxY - 2] {
            m.toast = nil
            m.gridMouseDown(CGPoint(x: x, y: y)); m.gridMouseDragged(CGPoint(x: x, y: y + 90), option: false); m.gridMouseUp(CGPoint(x: x, y: y + 90), option: false)
            #expect(m.event(id: old.id)?.start == old.start && m.event(id: old.id)?.end == old.end && m.toast?.text == m.lockedReason(old))
        }
        m.toast = nil
        #expect(m.nudgeSelected(dx: 1, dy: 0) && m.event(id: old.id)?.start == old.start && m.toast?.text == m.lockedReason(old))
    }

    /// A drag in the all-day lane next to an all-day draft with guests: the question comes, the draft keeps its days.
    @Test func anAllDayDragDoesNotStretchTheDraftThatAsks() {
        let m = makeModelV4()
        let d = draft(m, allDay: true)
        m.dragAllDay(anchor: m.visibleDays[0], to: m.visibleDays[1], begin: true)
        m.dragAllDay(anchor: m.visibleDays[0], to: m.visibleDays[3], begin: false)
        #expect(m.overlay == .inviteGuests(d.id) && m.draft?.start == d.start && m.draft?.end == d.end)
    }

    /// HORION-78: the drag used to go on behind the question, and the drop saved it.
    @Test func aDragOfAnotherEventWaitsForTheQuestion() {
        let m = makeModelV4()
        m.gridGeometry = GridGeometry(dayWidth: 150, hourHeight: 46, dayCount: 7)
        let d = draft(m), pe = m.layout.timed[2].first { $0.event.title == "Reading" }!, r = m.gridGeometry.rect(for: pe)
        m.gridMouseDown(CGPoint(x: r.midX, y: r.midY))
        m.gridMouseDragged(CGPoint(x: r.midX, y: r.midY + 92))
        m.gridMouseDragged(CGPoint(x: r.midX, y: r.midY + 138))
        #expect(m.overlay == .inviteGuests(d.id) && m.press == nil && m.dragPreview == nil)
        m.gridMouseUp(.zero)
        #expect(m.event(id: pe.event.id)?.start == pe.event.start)
    }

    /// Settings opened over the question: the event comes back when Settings closes.
    @Test func theEventComesBackWhenTheQuestionWasReplaced() {
        let m = makeModelV4()
        let d = draft(m)
        m.select(eventID: "v4.wg")
        m.overlay = .settings
        m.overlay = nil
        #expect(m.selectedEventID == d.id && m.isDraftOpen)
    }

    @Test func theQuestionStartsOnTheChoiceWithoutMail() {
        let m = makeModelV4()
        _ = draft(m)
        m.submitDraft()
        #expect(press(m, ShortcutResolver.keyReturn) && store(m).notices.map(\.notify) == [false])
    }
}
