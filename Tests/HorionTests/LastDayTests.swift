import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-90: the first and the last day of an all-day event in the panel.
@MainActor
@Suite("First and last day")
struct LastDayTests {
    func day(_ d: Int) -> Date { DemoDataV4.day(10, d) }
    func stored(_ m: AppModel, _ id: String) -> CalendarEvent? { m.store.searchCorpus(around: m.now).first { $0.id == id } }
    func trip(_ m: AppModel, _ from: Int = 6, _ to: Int = 9, _ change: (inout CalendarEvent) -> Void = { _ in }) -> CalendarEvent {
        var e = CalendarEvent(calendarID: DemoDataV4.personal, title: "Trip", start: day(from), end: day(to), isAllDay: true)
        change(&e)
        e = try! m.store.create(e, notify: false)
        m.go(to: e.start)
        m.storeChanged()
        m.select(eventID: e.id)
        return e
    }
    func key(_ m: AppModel, _ code: UInt16) -> Bool { m.handlePanelKey(KeyInput(characters: "", keyCode: code), typing: true) }

    @Test func theLastDayIsPartOfTheEvent() {
        let m = makeModelV4(), e = trip(m)      // 6, 7, 8 October
        #expect(m.lastDay(e).day == day(8))
        #expect(m.setSelectedLastDay("10 Oct") && stored(m, e.id)?.start == day(6) && stored(m, e.id)?.end == day(11))
        #expect(m.toast?.text == "Ends Sat 10 Oct" && m.toast?.undo == true)
        m.undo()
        #expect(stored(m, e.id)?.end == day(9))
        // Google's end date is the day after
        #expect(m.setSelectedLastDay(day(6)) && m.selectedEvent?.end == day(7))
        let (from, to) = GoogleMapping.times(m.selectedEvent!, zone: m.math.timeZone)
        #expect(from.date == "2026-10-06" && to.date == "2026-10-07")
    }

    @Test func aDayBeforeTheFirstIsRefused() {
        let m = makeModelV4(), e = trip(m)
        #expect(!m.setSelectedLastDay("5 Oct") && !m.setSelectedLastDay("soon") && stored(m, e.id)?.end == day(9))
        m.openFieldPicker(.end)
        m.pickDate(day(5))
        #expect(m.panelMenus.open == .lastDay && stored(m, e.id)?.end == day(9), "the list stays open")
    }

    @Test func theFirstDayTakesTheEventAlong() {
        let m = makeModelV4(), e = trip(m)
        #expect(m.setSelectedDay("13 Oct") && stored(m, e.id)?.start == day(13) && stored(m, e.id)?.end == day(16))
    }

    @Test func overAClockChange() {
        let m = makeModelV4(), e = trip(m, 23, 24)      // clocks go back on 25 October
        #expect(m.setSelectedLastDay("26 Oct") && stored(m, e.id)?.end == day(27) && m.lastDay(stored(m, e.id)!).day == day(26))
        #expect(m.setSelectedDay("22 Oct") && stored(m, e.id)?.end == day(26))
    }

    @Test func theFieldHasThePicker() {
        let m = makeModelV4(), e = trip(m)
        #expect(m.panelStops.prefix(4) == [.title, .date, .end, .allDay])
        m.panelMenus.stop = .end
        m.openFieldPicker(.end)
        #expect(m.panelMenus.open == .lastDay && m.panelMenus.pickDay == day(8))
        m.fieldPickerTyped(.end, "12 Oct")
        #expect(m.panelMenus.pickDay == day(12))
        #expect(key(m, ShortcutResolver.keyRight) && key(m, ShortcutResolver.keyReturn))
        #expect(m.panelMenus.open == nil && stored(m, e.id)?.end == day(14))
    }

    @Test func guestsHearOfItOnlyWhenTold() {
        let m = makeModelV4(), store = m.store as! DemoStore
        let e = trip(m) { $0.attendees = [Attendee(email: "me@example.com", isOrganizer: true, isMe: true, status: .confirmed), Attendee(email: "theo.park@example.com")] }
        let before = store.notices.count
        #expect(m.setSelectedLastDay(day(9)) && stored(m, e.id)?.end == day(9) && m.selectedEvent?.end == day(10) && store.notices.count == before)
        m.sendUnsent(notify: true)
        #expect(stored(m, e.id)?.end == day(10) && store.notices.last?.notify == true)
    }

    @Test func aSeriesAsksAndAllGetTheNewLength() throws {
        let m = makeModelV4(), store = m.store as! DemoStore
        _ = trip(m) { $0.recurrence = Recurrence(frequency: .weekly) }
        let open = try #require(m.index.events(on: day(6)).first { $0.title == "Trip" })
        m.select(eventID: open.id)
        #expect(m.setSelectedLastDay(day(9)) && m.overlay == .editRecurring(open.id))
        m.chooseEdit(open.id, .all)
        let all = store.series(of: try #require(m.selectedEvent))
        #expect(all.count > 10 && all.allSatisfy { m.math.daysBetween($0.start, $0.end) == 4 })
    }

    @Test func aNewEventHasOneDay() {
        let m = makeModelV4()
        m.createEvent(start: day(6), end: day(7), allDay: true)
        #expect(m.lastDay(m.selectedEvent!).day == day(6) && m.setSelectedLastDay(day(8)) && m.draft?.end == day(9))
        m.setSelectedAllDay(false)
        #expect(m.panelStops.prefix(4) == [.title, .date, .start, .end])
    }

    @Test func aWeekdayCountsFromTheFirstDay() {
        let m = makeModelV4(), e = trip(m, 12, 13)      // Monday; today is the 4th
        #expect(m.setSelectedLastDay("fri") && stored(m, e.id)?.end == day(17))
        #expect(!m.setSelectedLastDay("tomorrow"), "that is the 5th")
    }

    @Test func addedDaysStayWhenItGetsHoursAgain() {
        let m = makeModelV4(), s = m.math.date(on: day(1), minutes: 720)
        m.createEvent(start: s, end: s.addingTimeInterval(3600))
        m.setSelectedAllDay(true)
        m.setSelectedAllDay(false)
        #expect(m.selectedEvent?.end == s.addingTimeInterval(3600))
        m.setSelectedAllDay(true)
        #expect(m.setSelectedLastDay(day(3)))
        m.setSelectedAllDay(false)
        #expect(m.selectedEvent?.start == s && m.selectedEvent?.end == m.math.date(on: day(3), minutes: 780))
    }

    @Test func aFirstDayTypedCountsForTheNextField() {
        let m = makeModelV4()
        _ = trip(m)
        m.panelMenus.pending = { _ = m.setSelectedDay("10 Nov") }
        m.panelFieldFocusChanged(.end)
        #expect(m.panelMenus.open == .lastDay && m.panelMenus.pickDay == DemoDataV4.day(11, 12))
    }

    @Test func aTripFromLastWeekOpensWhereItIsSeen() {
        let m = makeModelV4(), e = trip(m, -5, 6)
        m.go(to: m.now)
        let days = m.visibleDays
        m.panelOpen(m.index.event(id: e.id)!)
        #expect(m.visibleDays == days && m.selectedEventID == e.id)
    }

    @Test func severalDaysStayWhenItBecomesAllDay() {
        let m = makeModelV4(), at = { (d: Int, h: Int) in m.math.date(on: day(d), minutes: h * 60) }
        // from Tuesday 18:00: to Thursday, to Thursday 24:00, a night
        for (end, last) in [(at(8, 15), 9), (day(9), 9), (at(7, 2), 7)] {
            let e = trip(m) { $0.isAllDay = false; $0.start = at(6, 18); $0.end = end }
            m.setSelectedAllDay(true)
            #expect(stored(m, e.id)?.start == day(6) && stored(m, e.id)?.end == day(last))
            m.setSelectedAllDay(false)
            #expect(stored(m, e.id)?.start == e.start && stored(m, e.id)?.end == end)
        }
        // made shorter in between
        let e = trip(m) { $0.isAllDay = false; $0.start = at(6, 18); $0.end = at(8, 15) }
        m.setSelectedAllDay(true)
        #expect(m.setSelectedLastDay(day(6)))
        m.setSelectedAllDay(false)
        #expect(stored(m, e.id)!.end > e.start && m.math.isSameDay(stored(m, e.id)!.end, e.start))
    }

    @Test func theListAndReturnMeanTheSame() {
        let m = makeModelV4()
        _ = trip(m) { $0.isAllDay = false; $0.start = m.math.date(on: day(6), minutes: 600); $0.end = m.math.date(on: day(7), minutes: 900) }
        m.openFieldPicker(.end)
        m.fieldPickerTyped(.end, "00:00")
        #expect(m.highlightedMinutes == 1440 && m.setSelectedEnd(0) && m.selectedEvent?.end == day(8))
        let e = trip(m, 12, 13)      // today is the 4th
        m.openFieldPicker(.end)
        m.fieldPickerTyped(.end, "fri")
        #expect(m.panelMenus.pickDay == day(16) && m.setSelectedLastDay("fri") && stored(m, e.id)?.end == day(17))
    }
}
