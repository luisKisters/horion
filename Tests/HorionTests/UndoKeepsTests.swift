import Testing
import Foundation
import EventKit
import HorionKit
@testable import Horion

@MainActor
@Suite("Undo and edits keep what an event had")
struct UndoKeepsTests {
    let store = RenamingStore()
    let m: AppModel
    init() { m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false) }
    var ten: Date { m.math.date(on: DemoDataV4.weekStart, minutes: 600) }

    /// A saved event at 10:00, open.
    func made() throws -> CalendarEvent {
        m.createEvent(start: ten, end: ten.addingTimeInterval(3600))
        m.updateSelected { $0.title = "Paint" }
        m.saveDraft()
        return try #require(store.events.first)
    }
    func shift(_ hours: Double) { m.updateSelected { $0.start += hours * 3600; $0.end += hours * 3600 } }

    @Test func theKeyboardStaysInThePanelWhenTheIDChanges() throws {
        let e = try made(), visit = m.panelState.visit
        // 14:00 typed as the start, then Tab
        m.panelFieldFocusChanged(.start)
        m.panelMenus.pending = { m.setSelectedStart(14 * 60) }
        m.panelFieldFocusChanged(.end)
        #expect(m.selectedEventID != e.id && m.selectedEvent?.start == ten.addingTimeInterval(4 * 3600))
        #expect(m.panelMenus.stop == .end && m.panelMenus.open == .endTime && m.panelState.visit == visit, "the same panel, on the end field")
        m.select(eventID: nil)
        #expect(m.panelMenus.stop == nil && m.panelMenus.open == nil && m.panelState.visit > visit)
    }

    @Test func allDayOnAndOffKeepsTheTime() throws {
        _ = try made()
        m.setSelectedStart(14 * 60)
        #expect(m.setSelectedEnd(15 * 60 + 30))
        m.setSelectedAllDay(true)
        m.setSelectedAllDay(false)
        #expect(store.events.map(\.start) == [ten.addingTimeInterval(4 * 3600)] && store.events.map(\.end) == [ten.addingTimeInterval(5.5 * 3600)])
    }

    @Test func allDayOnAndOffKeepsTheTimeOfASeries() throws {
        for i in 0..<3 {
            let s = m.math.addDays(ten, i * 7)
            store.add(CalendarEvent(id: "", seriesID: "swim", calendarID: DemoDataV4.personal, title: "Swim", start: s, end: s + 5400, recurrence: Recurrence(frequency: .weekly)))
        }
        m.storeChanged()
        m.select(eventID: try #require(m.index.events(on: ten).first { $0.title == "Swim" }).id)
        for on in [true, false] {
            m.setSelectedAllDay(on)
            m.chooseEdit(try #require(m.selectedEventID), .all)
            #expect(store.events.allSatisfy { $0.isAllDay == on })
        }
        #expect(m.selectedEvent?.start == ten && m.selectedEvent?.end == ten + 5400)
    }

    @Test func undoOfANewEventWorksAfterItsTimeChanged() throws {
        _ = try made()
        shift(2)
        #expect(store.events.map(\.start) == [ten.addingTimeInterval(7200)])
        m.undo()
        #expect(store.events.map(\.start) == [ten])
        m.undo()
        #expect(store.events.isEmpty && m.toast?.text != "Could not undo")
    }

    /// Words have no undo of their own: a new event that goes with them can come back.
    @Test func undoOfANewEventOffersItsNewWordsBack() throws {
        _ = try made()
        m.updateSelected { $0.title = "Paint the wall" }
        m.select(eventID: nil)
        m.undo()
        #expect(store.events.isEmpty && m.toast?.undo == true && m.toast?.text.contains("Paint the wall") == true)
        m.undo()
        #expect(store.events.map(\.title) == ["Paint the wall"])
    }

    /// Words that wait for "Send update" come back as they were: not sent.
    @Test func undoOfANewEventOffersWhatWasNotSentToo() throws {
        let e = try made()
        m.edits.unsent[e.id] = UnsentEdit(base: e, edited: { var x = e; x.title = "Paint the wall"; return x }())
        m.select(eventID: nil)
        m.undo()
        #expect(store.events.isEmpty && m.edits.unsent.isEmpty && m.toast?.undo == true)
        m.undo()
        let back = try #require(store.events.first)
        #expect(back.title == "Paint" && m.edits.unsent[back.id]?.edited.title == "Paint the wall" && m.edits.unsent[back.id]?.base.title == "Paint")
    }

    /// The same for a new series, which goes and comes back as a whole.
    @Test func undoOfANewSeriesOffersWhatWasNotSentToo() throws {
        let m = makeModelV4(), id = try #require(m.createEvent(start: ten, end: ten + 3600)).id
        m.updateSelected { $0.title = "Paint"; $0.recurrence = Recurrence(frequency: .weekly) }
        m.saveDraft()
        let e = try #require(m.event(id: id))
        m.edits.unsent[id] = UnsentEdit(base: e, edited: { var x = e; x.title = "Paint the wall"; return x }())
        m.select(eventID: nil)
        m.undo()
        let stored = { m.store.searchCorpus(around: m.now).contains { $0.id == id } }
        #expect(!stored() && m.edits.unsent.isEmpty)
        m.undo()
        #expect(stored() && m.edits.unsent[id]?.edited.title == "Paint the wall" && m.edits.unsent[id]?.base.title == "Paint")
    }

    /// Another time zone between the two undos: an all-day event stays on its day.
    @Test func whatWasNotSentKeepsItsDayInAnotherTimeZone() throws {
        m.createEvent(start: m.math.startOfDay(ten), end: m.math.addDays(m.math.startOfDay(ten), 1), allDay: true)
        m.updateSelected { $0.title = "Paint" }
        m.saveDraft()
        let e = try #require(store.events.first), away = CalendarMath(timeZone: try #require(TimeZone(identifier: "America/Los_Angeles")))
        m.edits.unsent[e.id] = UnsentEdit(base: e, edited: { var x = e; x.title = "Paint the wall"; return x }())
        m.select(eventID: nil)
        m.undo()
        m.edits.keepDays(from: m.math, in: away)
        m.undo()
        let u = try #require(m.edits.unsent.values.first)
        #expect(u.edited.title == "Paint the wall" && u.edited.start == away.keepingDay(e.start, from: m.math) && u.base.start == u.edited.start)
    }

    /// Google puts the call link into the place or the notes: nobody typed that.
    @Test func theCallLinkIsNoNewWord() {
        var was = CalendarEvent(calendarID: "c", title: "Talk", start: ten, end: ten + 3600, conferencing: "https://zoom.us/j/1"), e = was
        e.location = was.conferencing
        #expect(!EditSession.hasNewWords(e, since: was))
        was.location = "Hall"; e.location = "Hall"; e.notes = was.conferencing
        #expect(!EditSession.hasNewWords(e, since: was))
        e.notes += " bring cake"
        #expect(EditSession.hasNewWords(e, since: was))
    }

    @Test func everyStepIsUndoneAfterADelete() throws {
        let e = try made()
        var moved = e; moved.start += 3600; moved.end += 3600
        m.commitMove(moved, old: e)
        #expect(m.delete(try #require(m.selectedEvent), span: .this))
        m.undo()
        #expect(store.events.map(\.start) == [ten.addingTimeInterval(3600)])
        m.undo()
        #expect(store.events.map(\.start) == [ten])
        m.undo()
        #expect(store.events.isEmpty)
    }

    /// Guests that wait for "Send update" are not written with the old time, and the event on screen moves back.
    @Test func undoOfAMoveLeavesUnsentGuestsUnsent() throws {
        store.canSendUpdates = true
        let e = try made()
        var moved = e; moved.start += 3600; moved.end += 3600
        m.commitMove(moved, old: e)
        let id = try #require(m.selectedEventID)
        let base = try #require(m.event(id: id))
        var edited = base
        edited.attendees = [Attendee(email: "me@example.com", isOrganizer: true, isMe: true, status: .confirmed), Attendee(email: "lea.brandt@example.org", status: .needsAction)]
        m.edits.unsent[id] = UnsentEdit(base: base, edited: edited)
        m.undo()
        #expect(store.events.map(\.start) == [ten] && store.events[0].attendees.isEmpty)
        let now = try #require(m.selectedEvent)
        #expect(now.start == ten && now.attendees.count == 2 && m.edits.unsent[now.id] != nil && m.edits.unsent.count == 1)
    }

    // MARK: Google

    /// Somebody's invitation that Google does not give back: said so, and never replaced by a copy that invites its guests.
    @Test func anInvitationIsNeverCopied() async throws {
        let server = DemoGoogleServer()
        let http = FakeHTTPClient { $0.method == "PATCH" ? (Data(), 403) : server.handle($0) }
        let g = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: http, token: { "t" }), zone: DemoDataV4.math.timeZone)
        g.deliver = GoogleStore.taskDeliver
        g.sync(); await g.idle()
        var said: String?
        g.onError = { said = $0 }
        let e = try #require(g.searchCorpus(around: .now).first { $0.title == "Family dinner" })
        #expect(!e.iAmOrganizer)
        try g.delete(e, span: .this, notify: false); await g.idle()
        _ = try g.restoreDeleted(e); await g.idle()
        #expect(said?.contains("Family dinner\u{201D} did not come back") == true && !http.sent.contains { $0.method == "POST" })
        #expect(!g.searchCorpus(around: .now).contains { $0.title == "Family dinner" })
    }

    /// Deleted and undone while Google has not even answered that the event was made.
    @Test func undoWhileTheNewEventIsOnItsWay() async throws {
        let server = DemoGoogleServer()
        let g = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: server.client, token: { "t" }), zone: DemoDataV4.math.timeZone)
        g.deliver = GoogleStore.taskDeliver
        g.sync(); await g.idle()
        let e = try g.create(CalendarEvent(calendarID: g.defaultCalendarID!, title: "Paint", start: ten, end: ten.addingTimeInterval(3600)))
        try g.delete(e, span: .this, notify: false)
        _ = try g.restoreDeleted(e)
        await g.idle()
        #expect(g.events(in: DateInterval(start: ten, duration: 3600)).filter { $0.title == "Paint" }.count == 1)
    }

    /// Undone and deleted again before Google answered the first delete: it stays deleted. Undone once: it shows at once.
    @Test func undoAndDeleteAgainWhileTheDeleteIsOnItsWay() async throws {
        let server = DemoGoogleServer()
        let g = GoogleStore(email: DemoGoogleServer.email, api: GoogleCalendarAPI(http: server.client, token: { "t" }), zone: DemoDataV4.math.timeZone)
        g.deliver = GoogleStore.taskDeliver
        g.sync(); await g.idle()
        func dinner() -> CalendarEvent? { g.searchCorpus(around: .now).first { $0.title == "Flat dinner" } }
        let e = try #require(dinner())
        try g.delete(e, span: .this, notify: false)
        _ = try g.restoreDeleted(e)
        #expect(dinner() == e)
        try g.delete(e, span: .this, notify: false)
        await g.idle()
        #expect(dinner() == nil)
        g.sync(); await g.idle()
        #expect(dinner() == nil)
    }

    /// A guest that another person added, or that is being sent right now, stays when the move is undone.
    @Test func undoOfAMoveKeepsGuestsTheStoreHas() throws {
        store.canSendUpdates = true
        let e = try made(), lea = Attendee(email: "lea.brandt@example.org", status: .needsAction)
        var moved = e; moved.start += 3600; moved.end += 3600
        m.commitMove(moved, old: e)
        let id = try #require(m.selectedEventID), base = try #require(m.event(id: id))
        var edited = base; edited.title = "Paint the door"
        m.edits.unsent[id] = UnsentEdit(base: base, edited: edited)
        var other = base; other.attendees = [lea]
        _ = try store.update(other, span: .this)
        m.undo()
        #expect(store.events.map(\.start) == [ten] && store.events[0].attendees == [lea] && store.events[0].title == "Paint")
    }

    /// More requests than the log keeps, while one answer is waited for.
    @Test func theRequestLogKeepsTheLastOnes() {
        let log = RequestLog()
        log.append("a")
        let before = log.count
        for i in 0..<60 { log.append("\(i)") }
        #expect(log.count == 61 && log.lines(after: before).count == 50 && log.lines(after: 60) == ["59"])
    }

    /// The first read of the contacts fails (offline): a later round reads them. Without the permission it is not asked again.
    @Test(arguments: [500, 403]) func contactsAreReadAgainAfterAFailure(status: Int) async throws {
        let server = DemoGoogleServer(), broken = Broken()
        let accounts = GoogleAccounts(config: GoogleConfig(clientID: nil), tokens: MemoryTokenStore(), http: server.client)
        let c = CompositeStore(base: DemoStore())
        accounts.attach(c, zone: DemoDataV4.math.timeZone, restore: false)
        let http = FakeHTTPClient { r in r.url.host == GooglePeopleAPI.base.host && broken.on ? (Data(), status) : server.handle(r) }
        accounts.connectDemo(http: http)
        try await waitOnMainLoop("the first round is over") { accounts.isIdle }
        #expect((accounts.accounts.first?.peopleCount ?? 0) == 0)
        broken.on = false
        accounts.syncAll()
        try await waitOnMainLoop("the second round is over") { accounts.isIdle }
        #expect(((accounts.accounts.first?.peopleCount ?? 0) > 0) == (status == 500))
    }
    final class Broken: @unchecked Sendable { private let lock = NSLock(); private var _on = true; var on: Bool { get { lock.withLock { _on } } set { lock.withLock { _on = newValue } } } }

    // MARK: This Mac's calendars. The events are never saved, and no calendar is read.

    /// ("Out of office" goes the same way, but EventKit keeps it only in a real calendar.)
    @Test func anEditSetsOnlyWhatChanged() throws {
        let math = DemoDataV4.math, ek = EKEvent(eventStore: EKEventStore())
        ek.title = "Trip"; ek.startDate = ten; ek.endDate = ten.addingTimeInterval(3600); ek.timeZone = nil
        ek.location = "Pier 4"
        let was = EventKitStore.makeEvent(ek, math: math)
        var e = was
        e.title = "Boat trip"
        EventKitStore.apply(e, to: ek, was: was)
        #expect(ek.title == "Boat trip" && ek.timeZone == nil && ek.location == "Pier 4" && ek.startDate == ten)
        // from all day to a time it gets a zone, and back it has none
        var day = e; day.isAllDay = true; day.start = math.startOfDay(ten); day.end = math.addDays(day.start, 1)
        EventKitStore.apply(day, to: ek, was: e)
        #expect(ek.isAllDay && ek.timeZone == nil)
        EventKitStore.apply(e, to: ek, was: day)
        #expect(!ek.isAllDay && ek.timeZone == math.timeZone)
    }
}
