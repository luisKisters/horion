import Testing
import Foundation
import HorionKit
@testable import Horion

/// The faults of the last read of the data code (HORION-100).
@MainActor
@Suite("Two quick changes of a series, and other calendars")
struct DataFaultTests {
    let base = SeriesUndoTests()
    var first: Date { base.first }

    /// `answered`: Google has taken the first change, but no round has brought it yet.
    @Test(arguments: [false, true]) func aDeleteRightAfterThisAndFollowingIsForTheNewSeries(answered: Bool) async throws {
        let (s, server, _) = try await base.google()
        let kept = base.all(s)[0], e = base.all(s)[1]
        try base.slip(.following, s, on: e)
        if answered { await s.idle() }
        try s.delete(try #require(s.events(in: DateInterval(start: e.start, duration: 86400)).first), span: .future, notify: false)
        #expect(s.isWriting, "quit waits for it")
        #expect(base.all(s).map(\.start) == [kept.start])
        try await settled(s)
        #expect(base.all(s).map(\.start) == [kept.start], "nothing comes back")
        #expect(server.main?.summary == "Yoga")
    }

    /// A later day of the new series, not the one that was moved.
    @Test func aRenameRightAfterThisAndFollowingFindsItsDay() async throws {
        let (s, _, _) = try await base.google()
        try base.slip(.following, s, on: base.all(s)[1])
        await s.idle()
        var last = try #require(base.all(s).last)
        last.title = "Last yoga"
        try s.update(last, span: .this)
        try await settled(s)
        #expect(base.all(s).filter { $0.title == "Last yoga" }.map(\.start) == [last.start + 7200] && base.all(s).last?.title == "Last yoga")
    }

    /// `other`: the second change is made on another day of the series, which still shows the old time.
    @Test(arguments: [false, true], [false, true]) func twoQuickChangesEndAtTheSecondTime(answered: Bool, other: Bool) async throws {
        let (s, server, _) = try await base.google()
        let was = base.all(s)
        var e = was[1]; e.start += 3600; e.end += 3600
        try s.update(e, base: was[1], span: .all, notify: false, done: nil)
        if answered { await s.idle(); #expect(s.events(in: DateInterval(start: was[1].start, duration: 7200)).first?.start == e.start, "it does not jump back") }
        let old = other ? was[0] : e
        var next = old; next.start = (other ? was[0] : was[1]).start + 7200; next.end = next.start + 3600
        try s.update(next, base: old, span: .all, notify: false, done: nil)
        try await settled(s)
        #expect(SeriesServer.date(server.main?.start) == first + 7200)
        #expect(base.all(s).first?.start == first + 7200 && Set(base.all(s).map(\.start)).count == base.all(s).count)
    }

    /// Monday goes to Tuesday an hour later for all weeks; Wednesday and Thursday get only the hour. What is done to Wednesday before the
    /// next round is not done to Thursday.
    @Test(arguments: [false, true]) func ofSeveralWeekdaysTheRightOneIsDeleted(answered: Bool) async throws {
        let server = SeriesServer(first: first), http = FakeHTTPClient { server.handle($0) }
        server.edit { $0.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE,TH"] }
        let s = GoogleStore(email: "me@example.com", api: GoogleCalendarAPI(http: http, token: { "t" }), zone: SeriesServer.zone)
        s.deliver = GoogleStore.taskDeliver
        await base.round(s)
        s.loadRecurrence(base.all(s)[1]); await s.idle()
        let days = base.all(s), monday = days[1], wednesday = days[2], thursday = days[3]
        try #require(monday.recurrence?.weekdays == [2, 4, 5])
        var e = monday; e.start += 25 * 3600; e.end += 25 * 3600
        try s.update(e, base: monday, span: .all, notify: false, done: nil)
        if answered { await s.idle() }
        try s.delete(try #require(base.all(s).first { $0.id == wednesday.id }), span: .this, notify: false)
        try await settled(s)
        let starts = Set(base.all(s).map(\.start))
        #expect(!starts.contains(wednesday.start + 3600) && starts.contains(thursday.start + 3600) && starts.contains(monday.start + 25 * 3600))
    }

    /// The app is in Honolulu, the series in Berlin: five hours later is another day here, not there.
    @Test(arguments: [false, true]) func theWeekdaysGoByTheSeriesTimeZone(answered: Bool) async throws {
        let server = SeriesServer(first: first), http = FakeHTTPClient { server.handle($0) }
        server.edit { $0.recurrence = ["RRULE:FREQ=WEEKLY;BYDAY=MO,WE,TH"] }
        let s = GoogleStore(email: "me@example.com", api: GoogleCalendarAPI(http: http, token: { "t" }), zone: try #require(TimeZone(identifier: "Pacific/Honolulu")))
        s.deliver = GoogleStore.taskDeliver
        await base.round(s)
        s.loadRecurrence(base.all(s)[1]); await s.idle()
        let days = base.all(s), monday = days[1], wednesday = days[2], thursday = days[3]
        var e = monday; e.start += 5 * 3600; e.end += 5 * 3600
        try s.update(e, base: monday, span: .all, notify: false, done: nil)
        if answered { await s.idle() }
        try s.delete(try #require(base.all(s).first { $0.id == thursday.id }), span: .this, notify: false)
        try await settled(s)
        let starts = Set(base.all(s).map(\.start))
        #expect(!starts.contains(thursday.start + 5 * 3600) && starts.contains(wednesday.start + 5 * 3600) && starts.contains(e.start))
    }

    /// Every day: a weekly rule would find its weekday again by itself.
    @Test func twoQuickMovesToAnotherDayEndOnTheSecond() async throws {
        let (s, server, _) = try await base.google()
        server.edit { $0.recurrence = ["RRULE:FREQ=DAILY;COUNT=6"] }
        await base.round(s)
        let was = base.all(s)[0]
        for day in 1...2 {
            var e = was, from = was
            e.start += Double(day) * 86400; e.end += Double(day) * 86400; from.start += Double(day - 1) * 86400; from.end += Double(day - 1) * 86400
            try s.update(e, base: from, span: .all, notify: false, done: nil)
            await s.idle()
        }
        try await settled(s)
        #expect(SeriesServer.date(server.main?.start) == first + 2 * 86400)
    }

    /// Everything that waited for a round has gone out, and a round has brought it.
    private func settled(_ s: GoogleStore) async throws {
        await base.round(s)
        try await waitOnMainLoop("nothing waits") { !s.isWriting && !s.isSyncing && s.settling.isEmpty }
        await base.round(s)
    }

    /// This Mac's calendars return the series' first event: undo of another calendar must not move the series to the opened day.
    @Test func undoOfAnotherCalendarKeepsTheTimes() throws {
        let store = RenamingStore()
        for i in 0..<5 { store.add(CalendarEvent(id: "", seriesID: "y", calendarID: DemoDataV4.personal, title: "Yoga", start: first + Double(i) * 604800, end: first + Double(i) * 604800 + 3600, recurrence: Recurrence(frequency: .weekly))) }
        let m = AppModel(store: store, options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false), before = store.events
        m.storeChanged()
        m.go(to: before[3].start); m.select(eventID: before[3].id)
        m.setSelectedCalendar(DemoDataV4.family)
        #expect(m.toast?.text.hasPrefix("The whole series moved to ") == true && store.events.allSatisfy { $0.calendarID == DemoDataV4.family })
        m.undo()
        #expect(store.events.map(\.start) == before.map(\.start) && store.events.allSatisfy { $0.calendarID == DemoDataV4.personal })
    }

    /// An event moves only between calendars of the same account's store. A new one can be saved anywhere.
    @Test func onlyCalendarsThatCanTakeTheEventAreOffered() async throws {
        let (g, _, _) = try await base.google(), demo = DemoStore()
        let m = AppModel(store: CompositeStore(base: demo, google: [g]), options: LaunchOptions.parse(["Horion", "--demo", "--freeze-clock"]), persist: false)
        m.storeChanged()
        let google = try #require(g.accounts.first?.calendars.first).id
        func offered() -> [String] { m.panelMenuChoices(.calendar).map(\.key) }
        let mine = try demo.create(CalendarEvent(calendarID: DemoDataV4.personal, title: "Mine", start: first + 86400, end: first + 90000), notify: false)
        m.storeChanged(); m.go(to: first); m.select(eventID: mine.id)
        #expect(offered().contains("menu:cal:\(DemoDataV4.family)") && !offered().contains("menu:cal:\(google)"))
        m.select(eventID: try #require(base.all(g).first).id)
        #expect(offered() == ["menu:cal:\(google)"])
    }
}
