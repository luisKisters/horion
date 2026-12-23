import Testing
import Foundation
import HorionKit
@testable import Horion

/// HORION-86: guests, times and the open event stay right after a change.
@MainActor
@Suite("After a change")
struct AfterAChangeTests {
    func stored(_ m: AppModel, _ id: String) -> CalendarEvent? { m.store.searchCorpus(around: m.now).first { $0.id == id } }
    /// A saved event of mine without guests, open.
    func saved(_ m: AppModel, from: (day: Int, hour: Int) = (1, 12), to: (day: Int, hour: Int) = (1, 13)) -> CalendarEvent {
        let at = { (t: (day: Int, hour: Int)) in m.math.date(on: DemoDataV4.day(10, t.day), minutes: t.hour * 60) }
        let e = try! m.store.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Night train", start: at(from), end: at(to)))
        m.storeChanged()
        m.select(eventID: e.id)
        return e
    }
    func times(_ m: AppModel) -> String {
        let e = m.selectedEvent!
        return "\(m.math.day(e.start)) \(m.fmt.time(e.start)) - \(m.math.day(e.end)) \(m.fmt.time(e.end))"
    }

    @Test func theFirstGuestWaitsForSendInvite() {
        let m = makeModelV4(), store = m.store as! DemoStore
        let e = saved(m)
        #expect(e.organizer == nil)
        m.addGuest("theo.park@example.com")
        #expect(!store.notices.contains { $0.kind == "update" } && m.edits.unsent[e.id] != nil && stored(m, e.id)?.attendees.isEmpty == true, "held, not saved without a word")
        #expect(m.panelFoot(m.selectedEvent!) == .send)
        m.sendUnsent(notify: true)
        #expect(store.notices.last?.notify == true && stored(m, e.id)?.attendees.count == 1)
    }

    @Test func theLastGuestTakenOffWaitsToo() {
        let m = makeModelV4()
        var e = saved(m)
        e.attendees = [Attendee(email: "me@example.com", isOrganizer: true, isMe: true, status: .confirmed), Attendee(email: "theo.park@example.com")]
        _ = try? m.store.update(e, span: .this)
        m.removeSelectedGuest(email: "theo.park@example.com", name: nil)
        #expect(m.edits.unsent[e.id] != nil && stored(m, e.id)?.attendees.count == 2)
    }

    @Test func timesPastMidnightStayWhole() {
        let m = makeModelV4()
        _ = saved(m, from: (1, 22), to: (2, 2))
        m.setSelectedStart(21 * 60)
        #expect(times(m) == "1 21:00 - 2 01:00")
        #expect(m.setSelectedEnd(3 * 60) && times(m) == "1 21:00 - 2 03:00")
        #expect(m.setSelectedEnd(23 * 60) && times(m) == "1 21:00 - 1 23:00")
        #expect(m.setSelectedEnd(25 * 60) && times(m) == "1 21:00 - 2 01:00", "the end list's next morning")
        #expect(m.timeKey(TimeSlots.slot(for: 25 * 60, in: m.timeChoices(.endTime))) == "time:1500")
        m.openFieldPicker(.end)
        #expect(m.panelMenus.highlight == "time:1500")
        m.fieldPickerTyped(.end, "02:00")
        #expect(m.panelMenus.highlight == "time:1560")
    }

    @Test func anEndKeepsTheDayALongEventEndsOn() {
        let m = makeModelV4()
        _ = saved(m, from: (1, 9), to: (3, 17))
        #expect(m.setSelectedEnd(18 * 60) && times(m) == "1 09:00 - 3 18:00")
        m.setSelectedStart(10 * 60)
        #expect(times(m) == "1 10:00 - 3 19:00")
        #expect(m.timeChoices(.endTime).last == 1440 && m.timeLength(20 * 60) == "58 h")
        #expect(m.setSelectedEnd(8 * 60) && times(m) == "1 10:00 - 3 08:00")
    }

    @Test func aWholeDayInHoursEndsOnItsDay() {
        let m = makeModelV4()
        _ = saved(m, from: (1, 0), to: (2, 0))
        #expect(m.setSelectedEnd(10 * 60) && times(m) == "1 00:00 - 1 10:00")
    }

    @Test func aSlipInTheEndIsStillRefused() {
        let m = makeModelV4()
        _ = saved(m, from: (1, 15), to: (1, 16))
        #expect(!m.setSelectedEnd(14 * 60) && !m.setSelectedEnd(15 * 60) && times(m) == "1 15:00 - 1 16:00")
    }

    @Test func aTimeChangedInThePanelCanBeUndone() {
        let m = makeModelV4()
        let e = saved(m)
        m.setSelectedStart(15 * 60)
        #expect(m.toast?.undo == true)
        m.undo()
        #expect(stored(m, e.id)?.start == e.start)
    }

    // MARK: The open event

    /// This Mac's calendars name an occurrence by its start: it has another id after its series moved.
    func series(_ m: AppModel, _ store: RenamingStore) -> CalendarEvent {
        let s = m.math.date(on: DemoDataV4.day(9, 22), minutes: 8 * 60)
        for i in 0..<4 { store.add(CalendarEvent(id: "", seriesID: "swim", calendarID: DemoDataV4.personal, title: "Swim", start: m.math.addDays(s, i * 7), end: m.math.addDays(s, i * 7).addingTimeInterval(3600), recurrence: Recurrence(frequency: .weekly))) }
        m.storeChanged()
        let open = m.index.events(on: DemoDataV4.day(9, 29)).first { $0.title == "Swim" }!
        m.select(eventID: open.id)
        return open
    }

    @Test func theMovedOccurrenceStaysOpen() {
        for span in [SpanChoice.all, .this] {
            let store = RenamingStore(), m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
            let e = series(m, store)
            m.setSelectedStart(10 * 60)
            #expect(m.overlay == .editRecurring(e.id))
            m.chooseEdit(e.id, span)
            let open = m.selectedEvent
            #expect(open.map { m.math.day($0.start) == 29 && m.fmt.time($0.start) == "10:00" } == true, "\(span)")
            #expect(open.map { o in m.index.event(id: o.id) != nil } == true, "not a copy the store no longer has")
        }
    }

    @Test func anEventDeletedElsewhereCloses() {
        let store = RenamingStore(), m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        let e = series(m, store)
        store.events.removeAll { $0.id == e.id }
        store.onChange?()
        #expect(m.selectedEventID == nil && m.keyState() == .rest)
    }

    @Test func anotherEventOfThatDayDoesNotTakeItsPlace() {
        let store = RenamingStore(), m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        let e = series(m, store)
        store.add(CalendarEvent(id: "", seriesID: "evening", calendarID: e.calendarID, title: e.title, start: e.start + 36000, end: e.end + 36000, recurrence: e.recurrence))
        store.events.removeAll { $0.id == e.id }
        store.onChange?()
        #expect(m.selectedEventID == nil)
    }

    @Test func anEventMovedElsewhereStaysOpen() {
        let store = RenamingStore(), m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        var e = CalendarEvent(id: "", calendarID: DemoDataV4.personal, title: "Dentist", start: DemoDataV4.day(9, 29), end: DemoDataV4.day(9, 29) + 3600)
        e.externalID = "uid"
        e = try! store.create(e)
        m.select(eventID: e.id)
        e.start += 7200; e.end += 7200
        _ = try? store.update(e, span: .this)
        #expect(m.selectedEvent?.start == e.start)
    }

    @Test func aSeriesMovedElsewhereStaysOpen() {
        let store = RenamingStore(), m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        var e = series(m, store)
        e.start += 7200; e.end += 7200
        _ = try? store.update(e, span: .all)
        #expect(m.selectedEvent.map { m.fmt.time($0.start) } == "10:00")
    }

    // MARK: Nothing typed is lost

    @Test func aRefusedEventComesBackWithUndo() {
        let m = makeModelV4()
        let s = m.math.date(on: DemoDataV4.day(10, 1), minutes: 12 * 60)
        let other = m.createEvent(start: s, end: s.addingTimeInterval(3600))!
        m.updateSelected { $0.title = "Being written" }
        m.restoreDraft(CalendarEvent(id: "refused", calendarID: DemoDataV4.personal, title: "Refused", start: s, end: s.addingTimeInterval(1800)), was: "temp")
        #expect(m.draft?.id == other.id)
        m.saveDraft()
        #expect(m.draft == nil)
        m.undo()      // takes the saved one back
        m.undo()
        #expect(m.draft?.title == "Refused")
    }

    @Test func quitTakesWhatAFieldHasTyped() {
        let m = makeModelV4()
        let e = saved(m)
        m.panelMenus.pending = { m.setSelectedStart(16 * 60) }
        #expect(m.prepareForQuit())
        #expect(stored(m, e.id).map { m.fmt.time($0.start) } == "16:00")
    }
}

/// Plays EventKit: an occurrence's id holds its start, and a change to a whole series returns its first event.
@MainActor
final class RenamingStore: CalendarStore {
    var events: [CalendarEvent] = []
    let base = DemoStore()
    var accounts: [CalendarAccount] { base.accounts }
    var teammates: [Teammate] { [] }
    var authorization: StoreAuthorization { .authorized }
    var defaultCalendarID: String? { base.defaultCalendarID }
    var canEditParticipants: Bool { false }
    var onChange: (() -> Void)?
    func requestAccess() async {}
    func refresh() {}
    /// Set: the editor holds changes that guests see, as with Google.
    var canSendUpdates = false
    private var made = 0
    private func named(_ e: CalendarEvent, _ base: some StringProtocol) -> CalendarEvent { var e = e; e.id = "\(base)@\(Int(e.start.timeIntervalSince1970))"; return e }
    func add(_ e: CalendarEvent) { events.append(named(e, e.seriesID ?? e.title)) }
    func events(in range: DateInterval) -> [CalendarEvent] { events.filter { $0.touches(range) } }
    func teammateEvents(_ email: String, in range: DateInterval) -> [CalendarEvent] { [] }
    func create(_ event: CalendarEvent, notify: Bool) throws -> CalendarEvent { made += 1; let e = named(event, "\(event.title) \(made)"); events.append(e); onChange?(); return e }      // a deleted event comes back as another one
    func update(_ event: CalendarEvent, base from: CalendarEvent?, span: EditSpan, notify: Bool, done: (@MainActor (String?) -> Void)?) throws -> CalendarEvent {
        let old = events.first { $0.id == event.id }!, by = event.start.timeIntervalSince(old.start), length = event.end.timeIntervalSince(event.start)
        var first: CalendarEvent?
        for i in events.indices where span.covers(events[i], of: old) {
            var e = event
            e.start = events[i].start + by; e.end = e.start + length
            events[i] = named(e, events[i].id.split(separator: "@")[0])
            first = first ?? events[i]
        }
        onChange?()
        return first!
    }
    func delete(_ event: CalendarEvent, span: EditSpan, notify: Bool) throws { events.removeAll { span.covers($0, of: event) }; onChange?() }
    func occurrence(of event: CalendarEvent, after: Bool) -> CalendarEvent? { events.occurrence(of: event, after: after) }
    func restoreDeletedSeries(_ event: CalendarEvent) {}
}
