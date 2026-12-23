import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-85: the panel and Settings as a new person uses them.
@MainActor
@Suite("The panel as a new person uses it")
struct PanelWalkTests {
    func stored(_ m: AppModel, _ id: String) -> CalendarEvent? { m.store.searchCorpus(around: m.now).first { $0.id == id } }
    func saved(_ m: AppModel, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        let s = m.math.date(on: DemoDataV4.day(10, 1), minutes: 720)
        var e = CalendarEvent(calendarID: DemoDataV4.personal, title: "Maths", start: s, end: s.addingTimeInterval(3600))
        change(&e)
        e = try! m.store.create(e, notify: false)
        m.storeChanged()
        m.select(eventID: e.id)
        return e
    }

    @Test func aNewRoomForOneLectureIsOfferedToAll() {
        for late in [false, true] {
            let store = DemoStore(); store.coalescesTextEdits = late
            let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
            let e = saved(m) { $0.recurrence = Recurrence(frequency: .weekly) }
            m.updateSelected { $0.location = "Room" }
            m.flushPendingEdit()
            m.updateSelected { $0.location = "Room 4" }
            m.flushPendingEdit()
            #expect(m.toast?.text == "Only this event changed" && store.series(of: m.selectedEvent!).filter { $0.location == "Room 4" }.count == 1)
            m.changeSeries(m.toast!.series!)
            let all = store.series(of: m.event(id: e.id)!)
            #expect(all.count > 10 && all.allSatisfy { $0.location == "Room 4" } && Set(all.map(\.start)).count == all.count)
        }
    }

    @Test func oneLecturesOwnWordsStayItsOwn() throws {
        let m = makeModelV4(), store = m.store as! DemoStore
        let e = saved(m) { $0.recurrence = Recurrence(frequency: .weekly) }
        var next = try #require(store.occurrence(of: m.selectedEvent!, after: true))
        next.notes = "Exam"
        try store.update(next, span: .this)
        m.updateSelected { $0.location = "Room 4" }
        m.changeSeries(try #require(m.toast?.series))
        #expect(store.series(of: m.event(id: e.id)!).allSatisfy { $0.location == "Room 4" })
        #expect(store.series(of: m.event(id: e.id)!).filter { $0.notes == "Exam" }.count < 2)
        // opened again: only the new change is on offer
        m.updateSelected { $0.title = "Maths 2" }
        m.deselect(); m.select(eventID: e.id)
        m.updateSelected { $0.reminders = [60] }
        #expect(m.toast?.series.map { $0.base.title } == "Maths 2")
    }

    @Test func aSingleEventOffersNothing() {
        let m = makeModelV4()
        _ = saved(m)
        m.updateSelected { $0.location = "Room 4" }
        #expect(m.toast == nil)
    }

    @Test func aGuestWithoutAnAddressIsNotSaved() {
        let m = makeModelV4()
        let e = saved(m)
        for typed in ["bob", "bob@", "bob@home"] {
            m.guestQueryChanged(typed)
            m.settleGuestQuery()
            #expect(m.toast?.text.contains(typed) == true && m.event(id: e.id)?.attendees.isEmpty == true)
        }
        m.guestQueryChanged("bob@example.com"); m.settleGuestQuery()
        m.guestQueryChanged("Bob@example.com"); m.settleGuestQuery()
        #expect(m.event(id: e.id)?.attendees.count == 1, "nobody twice")
    }

    @Test func withoutACalendarToWriteToNothingOpens() {
        let store = DemoStore()
        store.allCalendars.forEach { store.makeReadOnly($0.id) }
        let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.createAtNextFreeSlot()
        #expect(m.draft == nil && m.toast?.text.contains("no calendar") == true)
    }

    @Test func htmlNotesStayUntilTheyAreEdited() {
        let m = makeModelV4(), html = "<b>Agenda</b><br>Budget"
        let e = saved(m) { $0.notes = html }
        m.setSelectedNotes("Agenda\nBudget")        // the field says what it shows
        #expect(stored(m, e.id)?.notes == html)
        m.setSelectedNotes("Agenda\nBudget 2027")
        #expect(stored(m, e.id)?.notes == "Agenda\nBudget 2027")
    }

    @Test func aLockedEventSaysWhy() {
        let m = makeModelV4()
        let mine = saved(m)
        let theirs = saved(m) { $0.attendees = [Attendee(email: "jonas@example.com", name: "Jonas Weber", isOrganizer: true), Attendee(email: "me@example.com", isMe: true)] }
        #expect(m.lockedReason(mine) == nil && m.lockedReason(theirs) == "Only Jonas Weber can change this event")
    }

    @Test func settingsSayWhereNewEventsGo() throws {
        let m = makeModelV4()
        let control = try #require(m.settingsForm(.general).flatMap(\.rows).first { $0.title == "New events go to" }?.controls.first)
        guard case .choice(let titles, let on, let set) = control.kind else { Issue.record("a list"); return }
        #expect(titles.count > 1 && on != nil)
        let other = on == 0 ? 1 : 0
        set(other)
        #expect(m.newEventCalendarID == m.store.allCalendars.filter(\.isWritable)[other].id)
    }

    @Test func aSavedEventWithoutATitleIsNotCalledNew() {
        let m = makeModelV4(), e = saved(m) { $0.title = "" }
        #expect(e.spokenName(m.fmt, isNew: false).hasPrefix("(No title), ") && e.spokenName(m.fmt, isNew: true).hasPrefix("New event, "))
    }
}
